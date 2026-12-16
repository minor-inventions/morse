@preconcurrency import AVFoundation
@preconcurrency import FluidAudio
import Foundation
import MorseCore
import MorseSpeech
import MorseVoice

// Each command reads a JSON list that bench.py wrote and writes files or JSON beside it.
// Audio is 16 kHz mono float WAV both ways. Nothing is recorded, nothing leaves the Mac.

let rate = 16_000.0

func load(_ path: String) throws -> [Float] {
    let file = try AVAudioFile(forReading: URL(fileURLWithPath: path), commonFormat: .pcmFormatFloat32, interleaved: false)
    let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))!
    try file.read(into: buffer)
    let samples = Array(UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength)))
    return file.processingFormat.sampleRate == rate ? samples : resample(samples, from: file.processingFormat.sampleRate)
}

func resample(_ samples: [Float], from source: Double) -> [Float] {
    guard source != rate, !samples.isEmpty else { return samples }
    let inFormat = AVAudioFormat(standardFormatWithSampleRate: source, channels: 1)!
    let outFormat = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1)!
    let converter = AVAudioConverter(from: inFormat, to: outFormat)!
    converter.sampleRateConverterQuality = AVAudioQuality.max.rawValue
    let input = AVAudioPCMBuffer(pcmFormat: inFormat, frameCapacity: AVAudioFrameCount(samples.count))!
    input.frameLength = AVAudioFrameCount(samples.count)
    samples.withUnsafeBufferPointer { input.floatChannelData![0].update(from: $0.baseAddress!, count: samples.count) }
    let capacity = AVAudioFrameCount(Double(samples.count) * rate / source) + 1024
    let output = AVAudioPCMBuffer(pcmFormat: outFormat, frameCapacity: capacity)!
    nonisolated(unsafe) var given = false
    var error: NSError?
    converter.convert(to: output, error: &error) { _, status in
        if given { status.pointee = .endOfStream; return nil }
        given = true
        status.pointee = .haveData
        return input
    }
    return Array(UnsafeBufferPointer(start: output.floatChannelData![0], count: Int(output.frameLength)))
}

func save(_ samples: [Float], to path: String) throws {
    let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1)!
    let file = try AVAudioFile(forWriting: URL(fileURLWithPath: path), settings: format.settings)
    let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(max(1, samples.count)))!
    buffer.frameLength = AVAudioFrameCount(samples.count)
    samples.withUnsafeBufferPointer { buffer.floatChannelData![0].update(from: $0.baseAddress!, count: samples.count) }
    try file.write(from: buffer)
}

func readList(_ path: String) throws -> [[String: Any]] {
    try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: path))) as! [[String: Any]]
}

func writeJSON(_ value: Any, to path: String) throws {
    try JSONSerialization.data(withJSONObject: value, options: [.prettyPrinted, .sortedKeys])
        .write(to: URL(fileURLWithPath: path))
}

func seconds(_ started: ContinuousClock.Instant) -> Double {
    let d = started.duration(to: .now)
    return Double(d.components.seconds) + Double(d.components.attoseconds) / 1e18
}

/// [{"text", "voice": "kokoro"|"phonon", "out"}]: Morse's own voices, rendered on this Mac
/// from the models already here (never downloads them).
func render(_ list: String) async throws {
    let items = try readList(list)
    var voices: [String: any TextToSpeech] = [:]
    for item in items {
        let out = item["out"] as! String
        if FileManager.default.fileExists(atPath: out) { continue }
        let name = item["voice"] as! String
        if voices[name] == nil {
            switch name {
            case "kokoro":
                guard KokoroVoice.isDownloaded else { fatalError("Kokoro isn't on this Mac") }
                voices[name] = try await KokoroVoice.load()
            case "phonon":
                guard PhononVoice.isDownloaded else { fatalError("Phonon isn't on this Mac") }
                voices[name] = try await PhononVoice.load()
            default: fatalError("unknown voice \(name)")
            }
        }
        let audio = try await voices[name]!.speak(item["text"] as! String)
        try save(resample(audio.samples, from: audio.sampleRate), to: out)
        print("rendered", name, out.split(separator: "/").last!)
    }
}

/// [{"path", "windows": [[start, end], ...]}] (seconds) → out.f32 (192 floats per window, in
/// the order listed) and out.json (timing per window length). Windows run grouped by length,
/// so Core ML re-plans its graph only when the length changes, as it would live (one length).
/// Past 10 s (enrollments), the mean of 10 s pieces.
func embed(_ list: String, out: String) async throws {
    let items = try readList(list)
    let embedder = try await CampPlusEmbedder.load()
    _ = try await embedder.embed(audio: [Float](repeating: 0.01, count: 16_000))  // warm up
    struct Job { let index: Int; let path: String; let start: Double; let end: Double }
    var jobs: [Job] = []
    for item in items {
        for window in item["windows"] as! [[Double]] {
            jobs.append(Job(index: jobs.count, path: item["path"] as! String, start: window[0], end: window[1]))
        }
    }
    let order = jobs.sorted { (($0.end - $0.start), $0.index) < (($1.end - $1.start), $1.index) }
    var vectors = [[Float]](repeating: [Float](repeating: 0, count: CampPlusEmbedder.embeddingDim), count: jobs.count)
    var timing: [String: [Double]] = [:]
    var cache: (String, [Float])?
    var failed = 0
    for (n, job) in order.enumerated() {
        let audio: [Float]
        if let cache, cache.0 == job.path { audio = cache.1 } else { audio = try load(job.path); cache = (job.path, audio) }
        let a = min(audio.count, max(0, Int(job.start * rate))), b = min(audio.count, max(a, Int(job.end * rate)))
        let chunk = b - a >= 3_200 ? Array(audio[a..<b]) : [Float](repeating: 0, count: 3_200)
        let started = ContinuousClock.now
        do {
            let piece = 160_000
            if chunk.count <= piece {
                vectors[job.index] = try await embedder.embed(audio: chunk)
            } else {
                var sum = [Float](repeating: 0, count: CampPlusEmbedder.embeddingDim)
                for s in stride(from: 0, to: chunk.count - 16_000, by: piece) {
                    let v = try await embedder.embed(audio: Array(chunk[s..<min(chunk.count, s + piece)]))
                    for i in sum.indices { sum[i] += v[i] }
                }
                vectors[job.index] = sum
            }
        } catch {
            failed += 1
        }
        timing[String(format: "%.1f", job.end - job.start), default: []].append(seconds(started))
        if n % 5_000 == 0 { print("embedded \(n)/\(jobs.count)") }
    }
    let floats = vectors.flatMap { $0 }
    let data = floats.withUnsafeBufferPointer { Data(buffer: $0) }
    try data.write(to: URL(fileURLWithPath: out + ".f32"))
    var summary: [String: Any] = ["failed": failed]
    for (length, times) in timing where times.count >= 20 {
        let sorted = times.sorted()
        summary[length] = ["n": sorted.count, "median_ms": sorted[sorted.count / 2] * 1000,
                           "p90_ms": sorted[Int(Double(sorted.count) * 0.9)] * 1000]
    }
    try writeJSON(summary, to: out + ".json")
}

/// [{"mic", "ref", "out", "variant": "v1.2"|"v1.3"}]: LocalVQE, streamed 16 ms at a time the
/// way it would run live. Writes the cleaned mic; prints the real-time factor.
func vqe(_ list: String, out: String) async throws {
    let items = try readList(list)
    var managers: [String: LocalVqeManager] = [:]
    var spent: [String: Double] = [:], audio: [String: Double] = [:]
    for item in items {
        let path = item["out"] as! String
        if FileManager.default.fileExists(atPath: path) { continue }
        let chunk = LocalVqeChunk(rawValue: item["chunk"] as? String ?? "16ms")!
        let variant = item["variant"] as! String + " " + chunk.rawValue
        if managers[variant] == nil {
            let config = LocalVqeConfig(variant: LocalVqeVariant(rawValue: item["variant"] as! String)!, chunk: chunk)
            managers[variant] = try await LocalVqeManager(config: config)
        }
        let mic = try load(item["mic"] as! String)
        var ref = try load(item["ref"] as! String)
        if ref.count < mic.count { ref += [Float](repeating: 0, count: mic.count - ref.count) }
        ref = Array(ref.prefix(mic.count))
        let started = ContinuousClock.now
        let cleaned = try await managers[variant]!.process(mic: mic, reference: ref)
        spent[variant, default: 0] += seconds(started)
        audio[variant, default: 0] += Double(mic.count) / rate
        try save(cleaned, to: path)
    }
    var summary: [String: Any] = [:]
    for (variant, time) in spent { summary[variant] = ["seconds": time, "audio_seconds": audio[variant]!, "rtf": time / audio[variant]!] }
    try writeJSON(summary, to: out)
    print(summary)
}

/// [{"path", "start", "end"}] → [{"path", "start", "end", "text"}]: Parakeet, as Morse runs it.
func transcribe(_ list: String, out: String) async throws {
    let items = try readList(list)
    let parakeet = try await ParakeetSpeech.load(boosting: false)
    var results: [[String: Any]] = []
    var cache: [String: [Float]] = [:]
    for item in items {
        let path = item["path"] as! String
        if cache[path] == nil { cache = [path: try load(path)] }
        let audio = cache[path]!
        let a = max(0, Int((item["start"] as? Double ?? 0) * rate))
        let b = min(audio.count, Int((item["end"] as? Double ?? 1e9) * rate))
        var row = item
        row["text"] = b > a + 1_600 ? (try? await parakeet.transcribe(Array(audio[a..<b]))) ?? "" : ""
        results.append(row)
    }
    try writeJSON(results, to: out)
}

let args = CommandLine.arguments
switch args.count > 1 ? args[1] : "" {
case "render": try await render(args[2])
case "embed": try await embed(args[2], out: args[3])
case "vqe": try await vqe(args[2], out: args[3])
case "transcribe": try await transcribe(args[2], out: args[3])
default: print("own-voice-bench render|embed|vqe|transcribe <list.json> [out]")
}
