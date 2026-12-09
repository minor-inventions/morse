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
    private let stream: AsyncThrowingStream<String, any Error>
    private let reading: Task<Void, Never>

    public init(_ model: any Assistant, question: Question, sent: Double = ProcessInfo.processInfo.systemUptime) {
        name = model.name
        self.question = question
        self.sent = sent
        let (stream, continuation) = AsyncThrowingStream<String, any Error>.makeStream()
        self.stream = stream
        let reading = Task {
            do {
                for try await piece in model.answer(question) { continuation.yield(piece) }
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
    public func answer(_ asked: Question) -> AsyncThrowingStream<String, any Error> {
        guard asked == question else { return AsyncThrowingStream { $0.finish() } }
        return stream
    }

    /// The user talked on: drop the request and what's held.
    public func cancel() { reading.cancel() }
}
