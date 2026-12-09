@preconcurrency import FluidAudio
import Foundation
import WhisperKit

/// What one local run returns. Times are in milliseconds.
struct LocalRun: Sendable {
    var text: String
    /// End of audio → final text. For batch models that's the whole transcription,
    /// since they start when the key is released.
    var final: Double
    /// Streaming models only: start of the clip → the first words, with the clip fed
    /// at real-time speed.
    var first: Double?
}

/// A model that runs on this Mac.
protocol LocalEngine: Sendable {
    func run(samples: [Float], wav: URL) async throws -> LocalRun
    /// Peak memory of the process the model runs in, in MB.
    func peakMegabytes() -> Double?
    func stop()
}

extension LocalEngine {
    func peakMegabytes() -> Double? { Memory.peakMegabytes(pid: getpid()) }
    func stop() {}
}

enum Memory {
    /// The most memory the process ever had in use (its "footprint", as Activity Monitor
    /// counts it), GPU memory included on Apple silicon.
    static func peakMegabytes(pid: pid_t) -> Double? {
        var info = rusage_info_v4()
        let status = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V4, $0) }
        }
        return status == 0 ? Double(info.ri_lifetime_max_phys_footprint) / 1_048_576 : nil
    }

    /// The memory the process has in use now (`phys_footprint`), in MB.
    static func currentMegabytes(pid: pid_t) -> Double? {
        var info = rusage_info_v4()
        let status = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V4, $0) }
        }
        return status == 0 ? Double(info.ri_phys_footprint) / 1_048_576 : nil
    }
}

/// NVIDIA Nemotron 3.5 Transcribe Lite through FluidAudio: the full model's speech
/// encoder and CTC head, without its LLM.
struct NemotronLite: LocalEngine {
    let manager: NemotronTranscribeLiteManager

    static func load() async throws -> NemotronLite {
        let manager = try await NemotronTranscribeLiteManager.load()
        try await manager.warmup()
        return NemotronLite(manager: manager)
    }

    func run(samples: [Float], wav: URL) async throws -> LocalRun {
        let started = ContinuousClock.now
        let result = try await manager.transcribe(audio: samples)
        return LocalRun(text: result.text, final: ms(started.duration(to: .now)))
    }
}

/// Whisper large-v3-turbo on CoreML through Argmax's WhisperKit.
final class Whisper: LocalEngine, @unchecked Sendable {
    // @unchecked: WhisperKit isn't marked Sendable; the bench calls it from one task at a time.
    let kit: WhisperKit

    init(kit: WhisperKit) { self.kit = kit }

    static func load(model: String) async throws -> Whisper {
        let config = WhisperKitConfig(model: model, modelRepo: "argmaxinc/whisperkit-coreml", verbose: false, prewarm: true)
        let kit = try await WhisperKit(config)
        return Whisper(kit: kit)
    }

    func run(samples: [Float], wav: URL) async throws -> LocalRun {
        let options = DecodingOptions(language: "en", temperature: 0, skipSpecialTokens: true, withoutTimestamps: true)
        let started = ContinuousClock.now
        let results = try await kit.transcribe(audioArray: samples, decodeOptions: options)
        let text = results.map(\.text).joined(separator: " ").trimmingCharacters(in: .whitespaces)
        return LocalRun(text: text, final: ms(started.duration(to: .now)))
    }
}

/// A Python model in its own process (Tools/speech-bench/python/worker.py, run from an
/// isolated venv). The worker times itself, so the pipe between us isn't counted.
final class PythonWorker: LocalEngine, @unchecked Sendable {
    // @unchecked: the bench calls one method at a time from one task; nothing shares it.
    let process = Process()
    let input = Pipe()
    let output = Pipe()
    var lines: AsyncLineSequence<FileHandle.AsyncBytes>.AsyncIterator

    init(model: String, streaming: Bool) throws {
        let root = URL(fileURLWithPath: ProcessInfo.processInfo.environment["MORSE_CALLER_DIR"] ?? ".")
            .appendingPathComponent("Tools/speech-bench/python")
        process.executableURL = root.appendingPathComponent(".venv/bin/python")
        process.arguments = ["-I", root.appendingPathComponent("worker.py").path, model] + (streaming ? ["--stream"] : [])
        // Model downloads go under .build/ (git ignores it), never into the repo.
        let cache = URL(fileURLWithPath: ProcessInfo.processInfo.environment["MORSE_CALLER_DIR"] ?? ".")
            .appendingPathComponent(".build/speech-bench/models")
        var environment = ProcessInfo.processInfo.environment
        environment["HF_HOME"] = cache.appendingPathComponent("huggingface").path
        environment["MOONSHINE_VOICE_CACHE"] = cache.appendingPathComponent("moonshine").path
        environment["HF_HUB_DISABLE_TELEMETRY"] = "1"
        environment["PYTORCH_ENABLE_MPS_FALLBACK"] = "1"
        environment["TOKENIZERS_PARALLELISM"] = "false"
        process.environment = environment
        process.standardInput = input
        process.standardOutput = output
        lines = output.fileHandleForReading.bytes.lines.makeAsyncIterator()
        try process.run()
    }

    func waitUntilReady() async throws {
        while let line = try await lines.next() {
            if line.hasPrefix("READY") { return }
            if line.hasPrefix("ERROR") { throw Failure(description: line) }
        }
        throw Failure(description: "the Python worker exited before it was ready")
    }

    struct Reply: Decodable {
        let text: String
        let final_ms: Double
        let first_ms: Double?
        let error: String?
    }

    func run(samples: [Float], wav: URL) async throws -> LocalRun {
        input.fileHandleForWriting.write(Data("\(wav.path)\n".utf8))
        while let line = try await lines.next() {
            guard line.hasPrefix("{") else { continue }
            let reply = try JSONDecoder().decode(Reply.self, from: Data(line.utf8))
            if let error = reply.error { throw Failure(description: error) }
            return LocalRun(text: reply.text, final: reply.final_ms, first: reply.first_ms)
        }
        throw Failure(description: "the Python worker exited")
    }

    func peakMegabytes() -> Double? { Memory.peakMegabytes(pid: process.processIdentifier) }

    func stop() {
        try? input.fileHandleForWriting.close()
        process.waitUntilExit()
    }
}
