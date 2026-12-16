import Foundation
import Testing

@testable import MorseCore
@testable import MorsePipeline
@testable import MorseShell

/// How a request starts is the whole rule. Never what's focused, never the shape of the sentence.
@Suite struct RouteTests {
    /// Dictated questions Morse's users say all day into Claude Code and chat apps.
    static let questions = [
        "Can you explain why this test fails?", "ask Claude to rename the file", "What's on my screen?",
        "Ask what's on my screen", "How do LLMs work?", "type this into the box",
    ]

    @Test("The dictation key always dictates, even a question or one that starts with \"ask\"", arguments: questions)
    func dictationKeyNeverAsks(text: String) {
        #expect(Route.decide(start: .dictationKey, heard: text) == .dictate(text))
    }

    @Test("The assistant key always asks, exactly what was said", arguments: questions)
    func assistantKeyAlwaysAsks(text: String) {
        #expect(Route.decide(start: .assistantKey, heard: text) == .ask(text))
    }

    // MARK: Through the pipeline

    private func run(_ reply: String, start: Route.Start) async throws -> Outcome {
        let pipeline = Pipeline(speech: FixedSpeech(text: reply))
        return try await pipeline.run(
            testTone, context: Context(place: .prose), mode: .dictate, handoff: Routing(start: start)
        ).outcome
    }

    @Test("The assistant key's question comes out of the pipeline as a question, never as text to paste")
    func pipelineAsks() async throws {
        let outcome = try await run("What's on my screen?", start: .assistantKey)
        #expect(outcome == .handedOff("What's on my screen?"))
    }

    @Test("The dictation key's question comes out as text to paste, never as a question")
    func pipelineDictates() async throws {
        let outcome = try await run("Ask what's on my screen?", start: .dictationKey)
        guard case .paste(let text) = outcome else { Issue.record("expected text to paste, got \(outcome)"); return }
        #expect(text.contains("what's on my screen"))
    }

    @Test("An assistant question with no words is skipped, not sent")
    func emptyQuestion() async throws {
        #expect(try await run("", start: .assistantKey) == .skip(.noWords))
    }
}
