import AVFoundation
import Foundation
import Testing

@testable import MorseSpeech

/// Has macOS `say` speak a prompt, then transcribes it with the real model.
/// Slow (downloads ~400 MB the first time), so it only runs with MORSE_E2E=1:
/// `just test-e2e`.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["MORSE_E2E"] == "1"))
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

    private func words(_ text: String) -> [String] {
        text.lowercased().split(whereSeparator: { !$0.isLetter }).map(String.init)
    }

    /// 16 kHz mono samples of macOS `say` speaking `text`.
    private func spoken(_ text: String) throws -> [Float] {
        let wav = FileManager.default.temporaryDirectory.appendingPathComponent("morse-e2e-\(UUID().uuidString).wav")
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
