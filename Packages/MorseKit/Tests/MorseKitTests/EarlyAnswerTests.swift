import Foundation
import Synchronization
import Testing

@testable import MorseCore
@testable import MorseModels

/// Writes `pieces` a few milliseconds apart; counts requests, and notes when one was stopped.
private final class Streaming: Assistant, Sendable {
    let name = "Fake"
    let pieces: [String]
    let requests = Mutex(0)
    let stopped = Mutex(false)
    /// How many pieces it has written so far.
    let written = Mutex(0)
    init(_ pieces: [String]) { self.pieces = pieces }

    /// Waits (capped at 10 s) until `condition` holds.
    func wait(until condition: (Streaming) -> Bool) async throws {
        for _ in 0..<1000 where !condition(self) {
            try await Task.sleep(for: .milliseconds(10))  // timing-ok: polls for a condition, capped
        }
        #expect(condition(self), "Timed out waiting on the fake assistant")
    }

    func answer(_ question: Question) -> AsyncThrowingStream<String, any Error> {
        requests.withLock { $0 += 1 }
        let pieces = pieces
        return AsyncThrowingStream { continuation in
            let task = Task {
                for piece in pieces {
                    try? await Task.sleep(for: .milliseconds(20))  // timing-ok: paces the fake's output
                    if Task.isCancelled {
                        self.stopped.withLock { $0 = true }
                        return continuation.finish(throwing: CancellationError())
                    }
                    continuation.yield(piece)
                    self.written.withLock { $0 += 1 }
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

@Suite struct EarlyAnswerTests {
    @Test("Sent early, the answer is held and read in full later, from one request")
    func held() async throws {
        let model = Streaming(["It's ", "a pricing ", "page."])
        let question = Question(text: "What's this?")
        let early = EarlyAnswer(model, question: question)
        try await model.wait { $0.written.withLock { $0 } == 3 }  // the whole answer arrives before anyone reads it
        var text = ""
        for try await piece in early.answer(question) { text += piece }
        #expect(text == "It's a pricing page.")
        #expect(model.requests.withLock { $0 } == 1)
    }

    @Test("Asked a different question, it hands over nothing")
    func otherQuestion() async throws {
        let early = EarlyAnswer(Streaming(["Yes."]), question: Question(text: "Is it on?"))
        var pieces = 0
        for try await _ in early.answer(Question(text: "Is it off?")) { pieces += 1 }
        #expect(pieces == 0)
    }

    @Test("Dropped when the user talks on, the request stops")
    func cancel() async throws {
        let model = Streaming(Array(repeating: "word ", count: 50))
        let early = EarlyAnswer(model, question: Question(text: "Go"))
        try await model.wait { $0.written.withLock { $0 } > 0 }  // the request is under way
        early.cancel()
        try await model.wait { $0.stopped.withLock { $0 } }
    }
}
