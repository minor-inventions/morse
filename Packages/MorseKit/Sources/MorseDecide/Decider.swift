import Foundation

/// Answers a batch of `DecisionQuestion`s about one moment, in one call. Backends are
/// interchangeable: the rules, OpenAI Decisions, or any model added later.
public protocol Decider: Sendable {
    /// Shown in results: "rules", "openai:gpt-6-luna".
    var name: String { get }
    /// One answer per question, in the questions' order. A backend throws when the whole
    /// request failed; one question it couldn't answer comes back `.refused` or `.unanswered`.
    func decide(_ questions: [DecisionQuestion], in context: DecisionContext) async throws -> [DecisionAnswer]
    /// Opens the connection ahead of the first question. Carries no key and no question.
    func warm() async
}

extension Decider {
    public func warm() async {}
}

/// Why a whole request failed. Never carries the reply's body: it could quote the screen.
public enum DecisionFailure: Error, Equatable, Sendable {
    case timeout
    case malformed
    case rejectedKey
    case busy
    case failed

    /// How the questions it took down read: unanswered, for this reason.
    public var unanswered: DecisionAnswer.Unanswered {
        switch self {
        case .timeout: .timeout
        case .malformed: .malformed
        case .rejectedKey, .busy, .failed: .failed
        }
    }
}
