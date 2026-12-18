import Foundation
import MorseModels

/// OpenRouter v1 maps questions and answers by name. Unlike OpenAI, scores
/// and choices carry probability dictionaries and a predicate is called noul.
public struct OpenRouterDecisions: Decider {
    private let model: String
    private let key: String
    private let transport: DecisionsTransport
    public var name: String { "openrouter:" + model }

    public init(model: String, key: String, transport: DecisionsTransport = DecisionsTransport()) {
        self.model = model
        self.key = key
        self.transport = transport
    }

    public func warm() async {
        _ = try? await transport.router.resolve(model, for: .decisions)
    }

    public func decide(_ questions: [DecisionQuestion], in context: DecisionContext) async throws -> [DecisionAnswer] {
        guard DecisionQuestion.isValid(questions) else { throw DecisionFailure.malformed }
        let route = try await transport.router.resolve(model, for: .decisions)
        try Task.checkCancellation()
        var state: [[String: Any]] = [["type": "text", "text": context.text]]
        if let value = context.state {
            guard let data = try? JSONEncoder().encode(value) else { throw DecisionFailure.malformed }
            state.append(["type": "text", "text": String(decoding: data, as: UTF8.self)])
        }
        for image in context.images {
            guard ["image/png", "image/jpeg"].contains(image.type), !image.data.isEmpty else {
                throw DecisionFailure.malformed
            }
            state.append(["type": "image_url", "image_url": ["url": image.dataURL]])
        }
        let payload: [String: Any] = [
            "model": model, "provider": route.routing, "state": state,
            "questions": Dictionary(uniqueKeysWithValues: questions.map { ($0.name, Self.question($0)) }),
        ]
        let json = try await transport.response(
            OpenRouterCatalog.base.appending(path: "decisions"), key: key, payload: payload)
        guard json["error"] == nil, json["truncated"] == nil || json["truncated"] as? Bool == false,
            let rows = json["answers"] as? [String: Any]
        else { throw DecisionFailure.malformed }
        return questions.map { question in
            let value = Self.value(question, rows[question.name] as? [String: Any] ?? [:])
            return Decisions.checked(
                DecisionAnswer(name: question.name, value: value, source: name), for: question, from: name)
        }
    }

    private static func question(_ q: DecisionQuestion) -> [String: Any] {
        var row: [String: Any] = ["instructions": q.instructions, "type": q.kind.rawValue]
        switch q.kind {
        case .predicate: row["type"] = "noul"
        case .choice: row["criteria"] = Dictionary(uniqueKeysWithValues: q.options.map { ($0, $0) })
        case .score:
            row["criteria"] = q.levels.map { $0.description.isEmpty ? $0.label : $0.label + ": " + $0.description }
        }
        return row
    }

    private static func value(_ question: DecisionQuestion, _ row: [String: Any]) -> DecisionAnswer.Value {
        let bad = DecisionAnswer.Value.unanswered(.malformed)
        let type = row["type"] as? String
        if type == "refusal" { return .refused }
        let confidence = OpenAIDecisions.number(row["confidence"])
        if row["confidence"] != nil, !(confidence.map { (0...1).contains($0) } ?? false) { return bad }
        let weights = row["probabilities"] as? [String: Any] ?? [:]
        let probabilities = weights.compactMapValues(OpenAIDecisions.number)
        if row["probabilities"] != nil {
            guard weights.count == probabilities.count, abs(probabilities.values.reduce(0, +) - 1) < 0.001 else {
                return bad
            }
        }
        switch (question.kind, type) {
        case (.predicate, "noul"):
            guard let value = OpenAIDecisions.number(row["noul"]) else { return bad }
            return .predicate(value)
        case (.choice, "choice"):
            guard let pick = row["choice"] as? String else { return bad }
            return .choice(pick, probabilities: probabilities, confidence: confidence)
        case (.score, "score"):
            // The risk gate also checks mass in the high and critical buckets.
            // Never let an incomplete distribution look like a low-risk answer.
            let values = question.levels.indices.compactMap { probabilities[String($0)] }
            guard let score = OpenAIDecisions.number(row["score"]), values.count == probabilities.count,
                values.count == question.levels.count
            else { return bad }
            return .score(score, probabilities: values, confidence: confidence)
        default: return bad
        }
    }
}
