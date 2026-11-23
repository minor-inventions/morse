import Foundation
import Testing

@testable import MorseCore
@testable import MorsePipeline
@testable import MorseSpeech

/// Stands in for the speech model. Records whether it was asked, so a test
/// can show that silence never reaches a model.
private actor FakeSpeech: SpeechToText {
    nonisolated let name = "Fake"
    private let reply: String
    private(set) var heardAnything = false

    init(reply: String) { self.reply = reply }

    func transcribe(_ samples: [Float]) async throws -> String {
        heardAnything = true
        return reply
    }
}

private struct Broken: Error {}

private actor BrokenSpeech: SpeechToText {
    nonisolated let name = "Broken"
    func transcribe(_ samples: [Float]) async throws -> String { throw Broken() }
}

/// One second of a quiet tone: loud enough to count as speech.
private let speech = (0..<16_000).map { Float(sin(Double($0) / 10)) * 0.1 }

@Suite struct PipelineTests {
    @Test("Speech comes back as text to paste")
    func pastesWhatWasSaid() async throws {
        let pipeline = Pipeline(speech: FakeSpeech(reply: "Run just check."))
        let result = try await pipeline.run(speech, context: Context(), mode: .dictate)
        #expect(result.outcome == .paste("Run just check."))
        #expect(result.took != nil)
    }

    @Test("A blocked microphone (exact zeros) is reported, and never reaches the model")
    func blockedMic() async throws {
        let model = FakeSpeech(reply: "You")
        let result = try await Pipeline(speech: model).run(
            Array(repeating: 0, count: 16_000), context: Context(), mode: .dictate)
        #expect(result.outcome == .skip(.micBlocked))
        #expect(result.took == nil)
        #expect(await model.heardAnything == false)
    }

    @Test(
        "Silence and mis-presses never reach the model",
        arguments: ["quiet room", "a tap, not speech"])
    func silence(clip: String) async throws {
        let samples =
            clip == "quiet room" ? Array(repeating: Float(0.0005), count: 16_000) : Array(speech.prefix(1_000))
        let model = FakeSpeech(reply: "You")
        let result = try await Pipeline(speech: model).run(samples, context: Context(), mode: .dictate)
        #expect(result.outcome == .skip(.silence))
        #expect(await model.heardAnything == false)
    }

    @Test(
        "A press too short to hold any audio is too short, not a blocked mic",
        arguments: [0, 800])
    func tooShortIsNotBlocked(count: Int) async throws {
        let model = FakeSpeech(reply: "You")
        let result = try await Pipeline(speech: model).run(
            Array(repeating: 0, count: count), context: Context(), mode: .dictate)
        #expect(result.outcome == .skip(.silence))
        #expect(await !model.heardAnything)
    }

    @Test("When the model hears no words, there's nothing to paste")
    func noWords() async throws {
        let result = try await Pipeline(speech: FakeSpeech(reply: "")).run(
            speech, context: Context(), mode: .dictate)
        #expect(result.outcome == .skip(.noWords))
    }

    @Test("A model failure reaches the caller")
    func modelFails() async {
        await #expect(throws: Broken.self) {
            try await Pipeline(speech: BrokenSpeech()).run(speech, context: Context(), mode: .dictate)
        }
    }
}
