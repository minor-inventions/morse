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
        let wav = FileManager.default.temporaryDirectory.appendingPathComponent("morse-e2e.wav")
        let say = Process()
        say.executableURL = URL(fileURLWithPath: "/usr/bin/say")
        say.arguments = ["--data-format=LEF32@16000", "-o", wav.path, said]
        try say.run()
        say.waitUntilExit()
        #expect(say.terminationStatus == 0)

        let file = try AVAudioFile(forReading: wav)
        let buffer = try #require(
            AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)))
        try file.read(into: buffer)
        let samples = Array(UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength)))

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
}
