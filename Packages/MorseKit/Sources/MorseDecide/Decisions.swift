import Foundation
import MorseCore

/// What the assistant asks: the rules first, the model only for what they're unsure of.
///
/// - A rules answer is final. Those questions never go to the model, so a model can't clear
///   a risk the rules flagged; it can only answer, and so raise, what they left open.
/// - One request per batch, holding just the questions the rules left open.
/// - Any failure leaves those questions unanswered: no model, a timeout, an error, a refusal or
///   a reply that doesn't fit. The safety gate then asks the user.
public struct Decisions: Sendable {
    /// How long the model may take for a batch. Past it, its questions are unanswered.
    public static let deadline: Duration = .seconds(3)

    public let rules: RulesDecider
    public let model: (any Decider)?
    let deadline: Duration
    let clock: any Sleeper

    public init(model: (any Decider)?, deadline: Duration = Self.deadline, clock: any Sleeper = .real) {
        rules = RulesDecider()
        self.model = model
        self.deadline = deadline
        self.clock = clock
    }

    /// One answer per question, in order. Never throws. A question that can't be asked (a
    /// one-option choice, a repeated name) is unanswered on its own; the rest still go ahead.
    public func decide(_ questions: [DecisionQuestion], in context: DecisionContext) async -> [DecisionAnswer] {
        let names = questions.map(\.name)
        var answers = questions.map { question in
            guard question.isValid, names.filter({ $0 == question.name }).count == 1 else {
                return DecisionAnswer.unanswered(question.name, .malformed)
            }
            return rules.decide([question], in: context)[0]
        }
        let open = answers.indices.filter { answers[$0].value == .unsure }
        guard !open.isEmpty else { return answers }
        guard let model else {
            for index in open { answers[index] = .unanswered(questions[index].name, .noModel) }
            return answers
        }
        let asked = open.map { questions[$0] }
        let replies: [DecisionAnswer]
        do {
            replies = try await within(deadline) { try await model.decide(asked, in: context) }
        } catch {
            let reason = (error as? DecisionFailure)?.unanswered ?? .failed
            for index in open { answers[index] = .unanswered(questions[index].name, reason, source: model.name) }
            return answers
        }
        for (index, question) in zip(open, asked) {
            let matches = replies.filter { $0.name == question.name }
            answers[index] = Self.checked(matches.count == 1 ? matches[0] : nil, for: question, from: model.name)
        }
        return answers
    }

    public func warm() async {
        await model?.warm()
    }

    /// A model's reply, only if it fits the question (`DecisionAnswer.fits`), or a refusal or
    /// failure, which stay unanswered. A missing or repeated reply, `.unsure`, or anything
    /// out of range is malformed.
    static func checked(
        _ reply: DecisionAnswer?, for question: DecisionQuestion, from source: String
    ) -> DecisionAnswer {
        guard let reply else { return .unanswered(question.name, .malformed, source: source) }
        switch reply.value {
        case .refused, .unanswered: return reply
        case .unsure: return .unanswered(question.name, .malformed, source: source)
        case .predicate, .choice, .score:
            return reply.fits(question) ? reply : .unanswered(question.name, .malformed, source: source)
        }
    }

    /// `work`'s result, or `DecisionFailure.timeout` once `limit` passes on `clock`; the
    /// loser is cancelled.
    func within<T: Sendable>(_ limit: Duration, _ work: @escaping @Sendable () async throws -> T) async throws -> T {
        let clock = clock
        return try await withThrowingTaskGroup(of: T?.self) { group in
            group.addTask { try await work() }
            group.addTask {
                try await clock.sleep(for: limit)
                return nil
            }
            defer { group.cancelAll() }
            guard let first = try await group.next(), let result = first else { throw DecisionFailure.timeout }
            return result
        }
    }
}

extension Decisions: Decider {
    public var name: String { model.map { "rules+\($0.name)" } ?? "rules" }
}
