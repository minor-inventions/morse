import Foundation

/// A question sent before Morse is sure the user has finished asking it: in the pause, as
/// soon as Smart Turn and the words both say it's over, while the last 0.3 s of the pause
/// runs out (docs/adr/0035-a-woken-turn-ends-when-an-on-mac-model-hears-the.md). The answer
/// is held as it streams in. If the turn ends as expected, `AssistantTurn` reads it like any
/// answer, the held part first; if the user talks on, `cancel` drops the request and
/// everything held.
///
/// It's an `Assistant` for one question only: asked anything else, it says nothing, so it
/// can't hand over an answer to a different question.
public final class EarlyAnswer: Assistant {
    public let name: String
    public let question: Question
    /// When it was sent, on the uptime clock (`TurnTimeline.now`).
    public let sent: Double
    /// The brain it asked, for the same answer's next request (a tool round, ADR 0043).
    private let model: any Assistant
    private let stream: AsyncThrowingStream<AssistantEvent, any Error>
    private let reading: Task<Void, Never>

    public init(_ model: any Assistant, question: Question, sent: Double = ProcessInfo.processInfo.systemUptime) {
        name = model.name
        self.model = model
        self.question = question
        self.sent = sent
        let (stream, continuation) = AsyncThrowingStream<AssistantEvent, any Error>.makeStream()
        self.stream = stream
        let reading = Task {
            do {
                for try await event in model.events(question) { continuation.yield(event) }
                continuation.finish()
            } catch {
                continuation.finish(throwing: error)
            }
        }
        self.reading = reading
        // The reader stopped (the answer was stopped, or the speculation dropped): so does the request.
        continuation.onTermination = { _ in reading.cancel() }
    }

    /// The held answer, for this question only; anything else gets an empty answer.
    public func events(_ asked: Question) -> AsyncThrowingStream<AssistantEvent, any Error> {
        // The same answer going on after its tools: straight to the brain.
        if asked.round != nil {
            var first = asked
            first.round = nil
            if first == question { return model.events(asked) }
        }
        guard asked == question else { return AsyncThrowingStream { $0.finish() } }
        return stream
    }

    /// The held answer's text (tool calls left out).
    public func answer(_ asked: Question) -> AsyncThrowingStream<String, any Error> {
        let events = events(asked)
        return AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    for try await case .text(let text) in events { continuation.yield(text) }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// The user talked on: drop the request and what's held.
    public func cancel() { reading.cancel() }
}
