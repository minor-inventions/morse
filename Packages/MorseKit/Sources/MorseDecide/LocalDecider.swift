import Foundation
import MorseModels

/// Perplexity's open decision model, run on this Mac (`LocalDecisionEngine`): no key, no
/// network, nothing leaves the Mac. Each question becomes lettered options the model scores;
/// this turns the scores into answers the way Perplexity's own code does (`protocol.answer`).
public struct LocalDecider: Decider {
    public static let model = "pplx-decider-flash-v1.3"
    public var name: String { "local:\(Self.model)" }
    let engine: any LocalDecisionEngine

    public init(engine: any LocalDecisionEngine) {
        self.engine = engine
    }

    public func decide(_ questions: [DecisionQuestion], in context: DecisionContext) async throws -> [DecisionAnswer] {
        guard DecisionQuestion.isValid(questions), let request = Self.request(questions, context) else {
            throw DecisionFailure.malformed
        }
        let rows: [[Double]]
        do {
            rows = try await engine.probabilities(request)
        } catch is CancellationError {
            throw CancellationError()
        } catch LocalDecisionError.unsupported {
            throw DecisionFailure.malformed
        } catch {
            throw DecisionFailure.failed
        }
        guard rows.count == questions.count else { throw DecisionFailure.malformed }
        return zip(questions, rows).map { question, row in
            guard let value = Self.value(question, row) else {
                return .unanswered(question.name, .malformed, source: name)
            }
            return DecisionAnswer(name: question.name, value: value, source: name)
        }
    }

    public func warm() async {
        await engine.prewarm()
    }

    /// What the model reads: the context's text, then its JSON state, the pictures, and each
    /// question's options. Nil when the state can't be written as JSON.
    static func request(_ questions: [DecisionQuestion], _ context: DecisionContext) -> LocalDecisionRequest? {
        var state = context.text
        if let json = context.state {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
            guard let data = try? encoder.encode(json), let text = String(data: data, encoding: .utf8) else {
                return nil
            }
            state += state.isEmpty ? text : "\n\n" + text
        }
        return LocalDecisionRequest(
            state: state, images: context.images.map(\.data), questions: questions.map(Self.question))
    }

    /// A predicate is the model's yes/no type ("noul") with its default option texts; a choice
    /// shows its options as they are; a score shows each level with its description.
    static func question(_ question: DecisionQuestion) -> LocalDecisionRequest.Question {
        let options =
            switch question.kind {
            case .predicate: ["No / false", "Yes / true"]
            case .choice: question.options
            case .score:
                question.levels.map { $0.description.isEmpty ? $0.label : "\($0.label): \($0.description)" }
            }
        return LocalDecisionRequest.Question(instructions: question.instructions, options: options)
    }

    /// The answer a row of probabilities gives, or nil when the row doesn't fit the question.
    static func value(_ question: DecisionQuestion, _ row: [Double]) -> DecisionAnswer.Value? {
        let expected =
            switch question.kind {
            case .predicate: 2
            case .choice: question.options.count
            case .score: question.levels.count
            }
        let total = row.reduce(0, +)
        guard row.count == expected, row.allSatisfy({ $0.isFinite && $0 >= 0 }), total.isFinite, total > 0 else {
            return nil
        }
        let p = row.map { $0 / total }
        let best = p.indices.max { p[$0] < p[$1] }!
        switch question.kind {
        case .predicate:
            return .predicate(p[1])
        case .choice:
            // How far the pick stands above an even spread, 0 to 1.
            let even = 1 / Double(p.count)
            let confidence = min(1, max(0, (p[best] - even) / (1 - even)))
            return .choice(
                question.options[best], probabilities: Dictionary(uniqueKeysWithValues: zip(question.options, p)),
                confidence: confidence)
        case .score:
            // How tightly the weight sits around the top level, against an even spread.
            let score = min(Double(p.count - 1), p.indices.reduce(0) { $0 + Double($1) * p[$1] })
            let distance = p.indices.reduce(0) { $0 + p[$1] * Double(abs($1 - best)) }
            let middle = Double(p.count - 1) / 2
            let baseline = p.indices.reduce(0) { $0 + abs(Double($1) - middle) } / Double(p.count)
            return .score(score, probabilities: p, confidence: max(0, 1 - distance / baseline))
        }
    }
}
