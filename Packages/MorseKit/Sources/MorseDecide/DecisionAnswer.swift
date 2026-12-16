import Foundation

/// The answer to one `DecisionQuestion`, or why there isn't one.
public struct DecisionAnswer: Sendable, Equatable {
    public enum Value: Sendable, Equatable {
        /// The probability the statement is true, 0 to 1.
        case predicate(Double)
        /// One of the question's options, with each option's probability when the model gave them.
        case choice(String, probabilities: [String: Double], confidence: Double?)
        /// A place on the scale, 0 to levels − 1 (maybe between two), with each level's probability
        /// (by index) when the model gave them.
        case score(Double, probabilities: [Double], confidence: Double?)
        /// The rules have no answer; the combinator asks the model.
        case unsure
        /// The model declined to answer.
        case refused
        /// Nobody answered: no model picked, it timed out, or its reply was unusable.
        case unanswered(Unanswered)
    }

    public enum Unanswered: String, Sendable, Equatable {
        /// No decision model is picked, or it has no key.
        case noModel
        case timeout
        /// The reply came but doesn't fit the question (wrong type, out of range, missing).
        case malformed
        /// The request failed: offline, an HTTP error, a rejected key.
        case failed
    }

    public var name: String
    public var value: Value
    /// Who answered: "rules", or the model's name. Empty when nobody did.
    public var source: String

    public init(name: String, value: Value, source: String = "") {
        self.name = name
        self.value = value
        self.source = source
    }

    public static func unanswered(_ name: String, _ reason: Unanswered, source: String = "") -> Self {
        Self(name: name, value: .unanswered(reason), source: source)
    }

    /// A real answer: not unsure, refused or unanswered. The gate asks the user otherwise.
    public var isAnswered: Bool {
        switch value {
        case .predicate, .choice, .score: true
        case .unsure, .refused, .unanswered: false
        }
    }

    /// A predicate's answer at even odds, or nil.
    public var yes: Bool? {
        if case .predicate(let probability) = value { return probability >= 0.5 }
        return nil
    }

    /// A choice's pick, or nil.
    public var choice: String? {
        if case .choice(let option, _, _) = value { return option }
        return nil
    }

    /// A score's nearest level index, or nil.
    public var level: Int? {
        if case .score(let score, _, _) = value { return Int(exactly: score.rounded()) }
        return nil
    }

    /// Whether this is a real answer `question` allows: its kind, probabilities in 0...1, one of
    /// its options, a score on its scale, every number finite. The combinator holds every
    /// backend to this, so no backend's reply can slip past the gate.
    func fits(_ question: DecisionQuestion) -> Bool {
        func unit(_ p: Double) -> Bool { p.isFinite && (0...1).contains(p) }
        func unitOrNone(_ p: Double?) -> Bool { p.map(unit) ?? true }
        guard question.isValid else { return false }
        switch (value, question.kind) {
        case (.predicate(let p), .predicate):
            return unit(p)
        case (.choice(let option, let probabilities, let confidence), .choice):
            return question.options.contains(option) && unitOrNone(confidence)
                && probabilities.allSatisfy { question.options.contains($0.key) && unit($0.value) }
        case (.score(let score, let probabilities, let confidence), .score):
            let top = Double(question.levels.count - 1)
            return score.isFinite && (0...top).contains(score) && unitOrNone(confidence)
                && (probabilities.isEmpty || probabilities.count == question.levels.count)
                && probabilities.allSatisfy(unit)
        default:
            return false
        }
    }
}
