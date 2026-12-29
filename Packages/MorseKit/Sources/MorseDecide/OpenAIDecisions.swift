import Foundation
import MorseModels

/// OpenAI's Decisions API (`POST /v1/decisions`, `gpt-6-luna`) with the user's OpenAI API
/// key: the same Keychain item cleanup and the assistant use. Sends the context's text, JSON
/// state and pictures, and the questions; nothing else. Billed per input token, no output
/// charge. Never logs a request or a reply.
public struct OpenAIDecisions: Decider {
    public static let endpoint = URL(string: "https://api.openai.com/v1/decisions")!
    public static let model = "gpt-6-luna"
    /// How long the connection may sit with nothing arriving. The combinator's deadline is
    /// shorter; this only stops a request outliving it.
    static let idleTimeout: TimeInterval = 5

    public var name: String { "openai:\(Self.model)" }
    private let key: String
    private let transport: DecisionsTransport

    public init(key: String, transport: DecisionsTransport = DecisionsTransport()) {
        self.key = key
        self.transport = transport
    }

    public func decide(_ questions: [DecisionQuestion], in context: DecisionContext) async throws -> [DecisionAnswer] {
        guard DecisionQuestion.isValid(questions) else { throw DecisionFailure.malformed }
        let json = try await transport.response(Self.endpoint, key: key, payload: Self.body(questions, context))
        return Self.answers(questions, json, source: name)
    }

    public func warm() async {
        await transport.warm(Self.endpoint)
    }

    /// The request: one user message (text, then state, then pictures) and the questions.
    static func body(_ questions: [DecisionQuestion], _ context: DecisionContext) -> [String: Any] {
        var parts: [[String: Any]] = []
        if !context.text.isEmpty { parts.append(["type": "input_text", "text": context.text]) }
        if let state = context.state { parts.append(["type": "input_json", "data": state.foundation]) }
        for image in context.images {
            parts.append(["type": "input_image", "image_url": image.dataURL, "detail": "auto"])
        }
        if parts.isEmpty { parts.append(["type": "input_text", "text": ""]) }
        return [
            "model": model,
            "input": [["role": "user", "content": parts]],
            "questions": questions.map(question),
        ]
    }

    static func question(_ question: DecisionQuestion) -> [String: Any] {
        var json: [String: Any] = [
            "type": question.kind.rawValue, "name": question.name, "instructions": question.instructions,
        ]
        switch question.kind {
        case .predicate: break
        case .choice: json["choices"] = question.options.map { ["value": $0] }
        case .score:
            json["levels"] = question.levels.map { level in
                level.description.isEmpty
                    ? ["label": level.label] : ["label": level.label, "description": level.description]
            }
        }
        return json
    }

    /// One answer per question, matched by name. A missing, refused or out-of-range answer
    /// is that question's alone; the others stand.
    static func answers(_ questions: [DecisionQuestion], _ json: [String: Any], source: String) -> [DecisionAnswer] {
        let rows = json["answers"] as? [[String: Any]] ?? []
        var byName: [String: [String: Any]] = [:]
        var repeated: Set<String> = []
        for row in rows {
            guard let name = row["name"] as? String else { continue }
            if byName[name] != nil { repeated.insert(name) }
            byName[name] = row
        }
        return questions.map { question in
            guard !repeated.contains(question.name), let row = byName[question.name] else {
                return .unanswered(question.name, .malformed, source: source)
            }
            let answer = DecisionAnswer(name: question.name, value: value(question, row), source: source)
            guard answer.isAnswered, !answer.fits(question) else { return answer }
            return .unanswered(question.name, .malformed, source: source)
        }
    }

    /// The row read as its kind of answer. Check the shape and score distribution here.
    /// `DecisionAnswer.fits` checks every range and option.
    static func value(_ question: DecisionQuestion, _ row: [String: Any]) -> DecisionAnswer.Value {
        let type = row["type"] as? String
        if type == "refusal" { return .refused }
        guard type == question.kind.rawValue else { return .unanswered(.malformed) }
        let confidence = number(row["confidence"])
        if present(row["confidence"]) && confidence == nil { return .unanswered(.malformed) }
        // Absent or null probabilities are none; anything else must be a list of rows.
        let items = present(row["probabilities"]) ? row["probabilities"] as? [[String: Any]] : []
        guard let items else { return .unanswered(.malformed) }
        switch question.kind {
        case .predicate:
            // A predicate keeps no confidence, so `fits` never sees it: check its range here.
            guard let p = number(row["probability"]), confidence.map({ (0...1).contains($0) }) ?? true
            else { return .unanswered(.malformed) }
            return .predicate(p)
        case .choice:
            guard let pick = row["choice"] as? String else { return .unanswered(.malformed) }
            var probabilities: [String: Double] = [:]
            for item in items {
                guard let option = item["value"] as? String, probabilities[option] == nil,
                    let p = number(item["probability"])
                else { return .unanswered(.malformed) }
                probabilities[option] = p
            }
            return .choice(pick, probabilities: probabilities, confidence: confidence)
        case .score:
            guard let score = number(row["score"]) else { return .unanswered(.malformed) }
            var probabilities = [Double](repeating: 0, count: items.isEmpty ? 0 : question.levels.count)
            var seen: Set<Int> = []
            for item in items {
                guard let value = number(item["value"]), let index = Int(exactly: value),
                    probabilities.indices.contains(index), seen.insert(index).inserted,
                    let p = number(item["probability"])
                else { return .unanswered(.malformed) }
                probabilities[index] = p
            }
            // Missing levels must never look like zero risk. Allow rounding as on OpenRouter.
            if present(row["probabilities"]) {
                guard seen.count == question.levels.count, abs(probabilities.reduce(0, +) - 1) < 0.001 else {
                    return .unanswered(.malformed)
                }
            }
            return .score(score, probabilities: probabilities, confidence: confidence)
        }
    }

    /// Whether a key holds a value: not missing, not JSON null.
    static func present(_ value: Any?) -> Bool {
        value != nil && !(value is NSNull)
    }

    static func number(_ value: Any?) -> Double? {
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() else { return nil }
        let double = number.doubleValue
        return double.isFinite ? double : nil
    }
}

extension DecisionsTransport {
    func response(_ endpoint: URL, key: String, payload: [String: Any]) async throws -> [String: Any] {
        // A non-finite number in `state` would make JSONSerialization raise, not throw.
        guard JSONSerialization.isValidJSONObject(payload) else { throw DecisionFailure.malformed }
        let body = try JSONSerialization.data(withJSONObject: payload)
        let status: Int
        let reply: Data
        do {
            (status, reply) = try await post(endpoint, key: key, body: body, timeout: OpenAIDecisions.idleTimeout)
        } catch let error as URLError {
            throw error.code == .timedOut || error.code == .cancelled ? DecisionFailure.timeout : DecisionFailure.failed
        }
        switch status {
        case 200..<300: break
        case 403 where OpenRouterCatalog.handles(endpoint): throw DecisionFailure.failed
        case 401, 403: throw DecisionFailure.rejectedKey
        case 429: throw DecisionFailure.busy
        default: throw DecisionFailure.failed
        }
        guard let json = try? JSONSerialization.jsonObject(with: reply) as? [String: Any] else {
            throw DecisionFailure.malformed
        }
        return json
    }
}
