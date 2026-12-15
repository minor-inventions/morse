import Foundation
import MorseControl
import MorseCore
import MorseSpeech
import Testing

@Suite("Spoken computer commands")
struct ControlVoiceTests {
    @Test("Silence, truncated audio, short presses and cancellation never reach the engine")
    func gate() async {
        let valid = Array(repeating: Float(0.08), count: Audio.sampleRate)
        let never: @Sendable ([Float]) async throws -> String = { _ in
            Issue.record("Unexpected transcription")
            return "Open Notes"
        }
        for clip in [[Float](repeating: 0, count: Audio.sampleRate), [Float](valid.prefix(99))] {
            await #expect(throws: ControlIssue.noSpeech) {
                try await ControlVoice.transcript(clip, interrupted: false, transcribe: never)
            }
        }
        await #expect(throws: ControlIssue.interrupted) {
            try await ControlVoice.transcript(valid, interrupted: true, transcribe: never)
        }
        await #expect(throws: ControlIssue.noSpeech) {
            try await ControlVoice.transcript(valid, interrupted: false) { _ in "  " }
        }
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await ControlVoice.transcript(valid, interrupted: false, transcribe: never)
        }
        await #expect(throws: CancellationError.self) { try await task.value }
    }

    @Test(
        "Recorded and typed commands yield the same step using the real local engine",
        .enabled(if: ProcessInfo.processInfo.environment["MORSE_CONTROL_SPEECH"] == "1"))
    func spokenCommands() async throws {
        let engine = try await ParakeetSpeech.load(.clean, boosting: false)
        for command in ["Open Notes", "Scroll down", "Turn on Line Numbers", "Click Wrap Lines"] {
            let samples = try EndToEndTests().spoken(command)
            let start = ContinuousClock.now
            let heard = try await ControlVoice.transcript(samples, interrupted: false) {
                try await engine.transcribe($0)
            }
            let read = try #require(ControlCommand.parse(heard))
            let typed = try #require(ControlCommand.parse(command))
            let targets = [
                ControlTarget(id: 1, name: "Line Numbers", role: .checkbox, checked: false),
                ControlTarget(id: 2, name: "Wrap Lines", role: .checkbox, checked: false),
            ]
            print("Control voice \(command) → \(heard) in \(start.duration(to: .now))")
            let spokenStep = read.map { $0.resolve(in: targets, applications: ["Notes"]) }
            let typedStep = typed.map { $0.resolve(in: targets, applications: ["Notes"]) }
            #expect(spokenStep == typedStep)
            guard case .ready = spokenStep.first else { Issue.record("No actionable step"); continue }
        }
    }
}
