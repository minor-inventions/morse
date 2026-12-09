import Foundation
import Testing

@testable import MorseCore
@testable import MorsePipeline
@testable import MorseSpeech

/// docs/adr/0024-the-way-a-request-starts-decides-dictation-or-as.md: how a request starts
/// decides dictation or assistant, never the shape of the sentence.
@Suite struct RouteTests {
    /// Dictated questions Morse's users say all day into Claude Code and chat apps.
    static let questions = [
        "Can you explain why this test fails?", "ask Claude to rename the file", "What's on my screen?",
        "Ask what's on my screen", "How do LLMs work?",
    ]

    @Test("The dictation key always dictates, even a question or one that starts with \"ask\"", arguments: questions)
    func dictationKeyNeverAsks(text: String) {
        for focused in [true, false, nil] as [Bool?] {
            #expect(
                Route.decide(start: .dictationKey, heard: text, editableFocused: focused, assistantOn: true)
                    == .dictate(text))
        }
    }

    @Test("With no assistant picked, everything is dictation: the wake word's \"ask\" too")
    func offMeansDictation() {
        for start in [Route.Start.dictationKey, .assistantKey, .wake] {
            #expect(
                Route.decide(start: start, heard: "Ask what's on my screen", editableFocused: false, assistantOn: false)
                    == .dictate("Ask what's on my screen"))
        }
    }

    @Test("The assistant key always asks, wherever the cursor is")
    func assistantKeyAsks() {
        for focused in [true, false, nil] as [Bool?] {
            #expect(
                Route.decide(
                    start: .assistantKey, heard: "How do LLMs work?", editableFocused: focused, assistantOn: true)
                    == .ask("How do LLMs work?"))
        }
        // A habit "ask" after the assistant key isn't part of the question.
        #expect(
            Route.decide(start: .assistantKey, heard: "Ask how do LLMs work?", editableFocused: true, assistantOn: true)
                == .ask("How do LLMs work?"))
    }

    @Test("After the wake word, \"ask\" asks and \"type\" types, and the word is dropped")
    func wakePrefixes() {
        #expect(
            Route.decide(start: .wake, heard: "Ask, what's on my screen?", editableFocused: true, assistantOn: true)
                == .ask("What's on my screen?"))
        #expect(
            Route.decide(start: .wake, heard: "type how do LLMs work?", editableFocused: false, assistantOn: true)
                == .dictate("How do LLMs work?"))
    }

    @Test("After the wake word with a text field focused, a question is dictation")
    func wakeIntoAField() {
        #expect(
            Route.decide(start: .wake, heard: "Can you explain this?", editableFocused: true, assistantOn: true)
                == .dictate("Can you explain this?"))
    }

    @Test("After the wake word with nothing to type into, it goes to the assistant")
    func wakeWithNothingFocused() {
        #expect(
            Route.decide(start: .wake, heard: "Can you explain this?", editableFocused: false, assistantOn: true)
                == .ask("Can you explain this?"))
    }

    @Test("When Morse can't tell what's focused, the wake word dictates: the safer mistake")
    func unknownFocusDictates() {
        #expect(
            Route.decide(start: .wake, heard: "What's this?", editableFocused: nil, assistantOn: true)
                == .dictate("What's this?"))
    }

    @Test("\"Ask\" only counts as the first word, never inside a sentence")
    func askInsideASentence() {
        #expect(
            Route.decide(start: .wake, heard: "Please ask Bob about it", editableFocused: true, assistantOn: true)
                == .dictate("Please ask Bob about it"))
        #expect(Route.dropping("ask", from: "asked him twice") == nil)
    }

    // MARK: Through the pipeline

    private func run(_ reply: String, start: Route.Start, focused: Bool?, wake: Bool = false) async throws -> Outcome {
        let pipeline = Pipeline(speech: RouteSpeech(reply: reply))
        let edges = wake ? SpokenEdges(phrase: ["hey", "jarvis"]) : nil
        let routing = Routing(start: start, editableFocused: focused, assistantOn: true)
        return try await pipeline.run(
            tone, context: Context(place: .prose), mode: .dictate, edges: edges, routing: routing
        ).outcome
    }

    @Test("A woken \"ask\" question comes out of the pipeline as a question, never as text to paste")
    func pipelineAsks() async throws {
        let outcome = try await run("Hey Jarvis, ask what's on my screen?", start: .wake, focused: true, wake: true)
        #expect(outcome == .ask("What's on my screen?"))
    }

    @Test("The dictation key's question comes out as text to paste, never as a question")
    func pipelineDictates() async throws {
        let outcome = try await run("Ask what's on my screen?", start: .dictationKey, focused: false)
        guard case .paste(let text) = outcome else { Issue.record("expected text to paste, got \(outcome)"); return }
        #expect(text.contains("what's on my screen"))
    }

    @Test("An assistant question with no words after \"ask\" is skipped, not sent")
    func emptyQuestion() async throws {
        #expect(try await run("Ask.", start: .assistantKey, focused: true) == .skip(.noWords))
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
