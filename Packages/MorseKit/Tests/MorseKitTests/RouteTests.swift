import Foundation
import Testing

@testable import MorseCore
@testable import MorsePipeline
@testable import MorseSpeech

/// docs/adr/0037-the-wake-word-is-the-assistant-s-and-each-action.md: how a request starts
/// is the whole rule. Never what's focused, never the shape of the sentence.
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

    @Test("The assistant key and the wake word always ask, whatever is said", arguments: questions)
    func assistantStartsAlwaysAsk(text: String) {
        for start in [Route.Start.assistantKey, .wake] {
            guard case .ask = Route.decide(start: start, heard: text) else {
                Issue.record("\(start) dictated \"\(text)\"")
                continue
            }
        }
    }

    @Test("A habit \"ask\" first is dropped from the question, after the key or the wake word")
    func askWordDropped() {
        #expect(Route.decide(start: .assistantKey, heard: "Ask how do LLMs work?") == .ask("How do LLMs work?"))
        #expect(Route.decide(start: .wake, heard: "Ask, what's on my screen?") == .ask("What's on my screen?"))
    }

    @Test("\"Type …\" after the wake word is a question like any other, not dictation")
    func typeIsGone() {
        #expect(Route.decide(start: .wake, heard: "type how do LLMs work?") == .ask("type how do LLMs work?"))
    }

    @Test("\"Ask\" only counts as the first word, never inside a sentence")
    func askInsideASentence() {
        #expect(Route.decide(start: .wake, heard: "Please ask Bob about it") == .ask("Please ask Bob about it"))
        #expect(Route.dropping("ask", from: "asked him twice") == nil)
    }

    // MARK: Through the pipeline

    private func run(_ reply: String, start: Route.Start, wake: Bool = false) async throws -> Outcome {
        let pipeline = Pipeline(speech: RouteSpeech(reply: reply))
        let edges = wake ? SpokenEdges(phrase: ["hey", "jarvis"]) : nil
        let routing = Routing(start: start)
        return try await pipeline.run(
            tone, context: Context(place: .prose), mode: .dictate, edges: edges, routing: routing
        ).outcome
    }

    @Test("A woken question comes out of the pipeline as a question, even with no \"ask\"")
    func pipelineAsksWithoutAsk() async throws {
        let outcome = try await run("Hey Jarvis, what's on my screen?", start: .wake, wake: true)
        #expect(outcome == .ask("What's on my screen?"))
    }

    @Test("A woken \"ask\" question comes out of the pipeline as a question, never as text to paste")
    func pipelineAsks() async throws {
        let outcome = try await run("Hey Jarvis, ask what's on my screen?", start: .wake, wake: true)
        #expect(outcome == .ask("What's on my screen?"))
    }

    @Test("The dictation key's question comes out as text to paste, never as a question")
    func pipelineDictates() async throws {
        let outcome = try await run("Ask what's on my screen?", start: .dictationKey)
        guard case .paste(let text) = outcome else { Issue.record("expected text to paste, got \(outcome)"); return }
        #expect(text.contains("what's on my screen"))
    }

    @Test("An assistant question with no words after \"ask\" is skipped, not sent")
    func emptyQuestion() async throws {
        #expect(try await run("Ask.", start: .assistantKey) == .skip(.noWords))
    }
}

private actor RouteSpeech: SpeechToText {
    nonisolated let name = "Fake"
    let reply: String
    init(reply: String) { self.reply = reply }
    func transcribe(_ samples: [Float]) async throws -> String { reply }
}

/// One second of a quiet tone: loud enough to count as speech.
private let tone = (0..<16_000).map { Float(sin(Double($0) / 10)) * 0.1 }
