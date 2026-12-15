import AVFoundation
import Foundation
import Testing

@testable import MorseSpeech

/// Has macOS `say` speak a prompt, then transcribes it with the real models.
/// Slow (downloads ~400 MB, and ~570 MB for Cohere Nano, the first time), so it only runs with MORSE_E2E=1:
/// `just test-e2e`.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["MORSE_E2E"] == "1"), .serialized)
struct EndToEndTests {
    @Test func transcribesASpokenPrompt() async throws {
        let said = "Refactor the use effect hook in the React component and open a PR on GitHub."
        let samples = try spoken(said)

        let speech = try await ParakeetSpeech.load()
        _ = try await speech.transcribe(samples)  // first run warms up the Neural Engine
        let started = ContinuousClock.now
        let heard = try await speech.transcribe(samples)
        let took = started.duration(to: .now)
        print("said:  \(said)\nheard: \(heard)\ntook:  \(took)")

        let lower = heard.lowercased()
        #expect(lower.contains("react") && lower.contains("github"))
        #expect(took < .seconds(1))
    }

    @Test("Verbatim keeps the \"um\"s that Clean drops")
    func verbatimKeepsFillers() async throws {
        let samples = try spoken("So, um, I think we should, um, ship it today.")
        let clean = try await ParakeetSpeech.load(.clean).transcribe(samples)
        let verbatim = try await ParakeetSpeech.load(.verbatim).transcribe(samples)
        print("clean:    \(clean)\nverbatim: \(verbatim)")
        #expect(!words(clean).contains("um"))
        #expect(words(verbatim).contains("um"))
    }

    @Test("Cohere Nano: loads, hears a prompt, and answers quickly once warm")
    func cohereTranscribes() async throws {
        let said = "Run pie test on test underscore pipeline dot pie, then open app model dot swift."
        let samples = try spoken(said)
        let loadStarted = ContinuousClock.now
        let speech = try await CohereSpeech.load()
        let load = loadStarted.duration(to: .now)
        var times: [Duration] = []
        var heard = ""
        for _ in 0..<20 {
            let started = ContinuousClock.now
            heard = try await speech.transcribe(samples)
            times.append(started.duration(to: .now))
        }
        times.sort()
        print("said:  \(said)\nheard: \(heard)\nload \(load), p50 \(times[10]), p95 \(times[19])")
        #expect(heard.lowercased().contains("pipeline"))
        #expect(times[10] < .milliseconds(250))
    }

    @Test("Cohere Nano: memory stays flat over many dictations (Core ML's Cohere grew 11.7 MB each)")
    func cohereMemoryIsFlat() async throws {
        let clips = try [
            "Open app model dot swift and run the tests.",
            "The quarterly report is attached, and revenue grew eight percent, mostly from the new plan.",
            "Push the branch.",
        ].map(spoken)
        let speech = try await CohereSpeech.load()
        for clip in clips { _ = try await speech.transcribe(clip) }
        let before = footprint()
        let count = 300
        for index in 0..<count { _ = try await speech.transcribe(clips[index % clips.count]) }
        let growth = (footprint() - before) / Double(count)
        print(
            "Cohere Nano: \(Int(before)) MB after warming up, \(String(format: "%.3f", growth)) MB more per dictation")
        #expect(growth < 0.5)
    }

    @Test("Switching engines gives the other one's memory back, and each still works after")
    func switchingGivesMemoryBack() async throws {
        let samples = try spoken("Push the branch and open a pull request.")
        let start = footprint()
        var cohere: CohereSpeech? = try await CohereSpeech.load()
        _ = try await cohere?.transcribe(samples)
        let loaded = footprint()
        cohere = nil
        try await Task.sleep(for: .seconds(3))
        let released = footprint()
        let parakeet = try await ParakeetSpeech.load(.clean, boosting: false)
        let heard = try await parakeet.transcribe(samples)
        cohere = try await CohereSpeech.load()
        let again = try await cohere?.transcribe(samples) ?? ""
        print("footprint MB: start \(Int(start)), Cohere loaded \(Int(loaded)), let go \(Int(released))")
        #expect(released < loaded - 300)
        #expect(heard.lowercased().contains("branch") && again.lowercased().contains("branch"))
    }

    /// What Activity Monitor calls this process's memory, GPU memory included, in MB.
    private func footprint() -> Double {
        var info = rusage_info_v4()
        let status = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0)
            }
        }
        return status == 0 ? Double(info.ri_phys_footprint) / 1_048_576 : 0
    }

    private func words(_ text: String) -> [String] {
        text.lowercased().split(whereSeparator: { !$0.isLetter }).map(String.init)
    }

    /// 16 kHz mono samples of macOS `say` speaking `text`.
    func spoken(_ text: String) throws -> [Float] {
        let wav = FileManager.default.temporaryDirectory.appendingPathComponent("morse-e2e-\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: wav) }
        let say = Process()
        say.executableURL = URL(fileURLWithPath: "/usr/bin/say")
        say.arguments = ["--data-format=LEF32@16000", "-o", wav.path, text]
        try say.run()
        say.waitUntilExit()
        #expect(say.terminationStatus == 0)

        let file = try AVAudioFile(forReading: wav)
        let buffer = try #require(
            AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)))
        try file.read(into: buffer)
        return Array(UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength)))
    }
}
