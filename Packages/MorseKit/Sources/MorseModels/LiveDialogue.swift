import Foundation

/// Never execute provider-supplied action arguments or text from the screen. The existing
/// planner receives the caller's words once, only after an explicit client delegation.
struct LiveDialogue {
    enum Event: Equatable {
        case ready, speech, closed
        case request(id: String, text: String)
        case clarify(String)
    }

    let model: LiveModel
    private var words = ""
    private var seen: Set<String> = []
    private var sources: [String: String] = [:]
    private var lastWord: ContinuousClock.Instant?

    init(_ model: LiveModel) { self.model = model }

    mutating func receive(_ data: Data, now: ContinuousClock.Instant = .now) throws -> Event? {
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw LiveFailure.connection
        }
        let kind = json[model == .openAI ? "type" : "event_type"] as? String
        switch (model, kind) {
        case (.openAI, "session.started"), (.google, "interaction.connected"): return .ready
        case (_, "error"), (.openAI, "session.closed"), (.google, "interaction.completed"),
            (.google, "interaction.cancelled"), (.google, "interaction.requires_reconnection"):
            return .closed
        case (.openAI, "session.input_transcript.delta"):
            return hear(json["delta"] as? String, now: now)
        case (.google, "output.transcript.start"):
            guard let id = json["transcript_id"] as? String else { return nil }
            sources[id] = json["source"] as? String
            return nil
        case (.google, "output.transcript.stop"):
            if let id = json["transcript_id"] as? String { sources[id] = nil }
            return nil
        case (.google, "output.transcript.delta"):
            let source = json["source"] as? String ?? sources[json["transcript_id"] as? String ?? ""]
            guard source == "user", json["transcription_type"] as? String != "interim" else { return nil }
            return hear(json["text"] as? String, now: now)
        case (.openAI, "session.delegation.created"):
            guard let delegation = json["delegation"] as? [String: Any], delegation["target"] as? String == "client"
            else { return nil }
            return request(delegation["id"] as? String, now: now)
        case (.google, "function_call"):
            guard json["name"] as? String == "computer" else { return nil }
            return request(json["call_id"] as? String, now: now)
        default: return nil
        }
    }

    private mutating func hear(_ text: String?, now: ContinuousClock.Instant) -> Event? {
        guard let text, !text.isEmpty else { return nil }
        if let lastWord, now - lastWord > .seconds(3) { words = "" }
        lastWord = now
        words += text
        return .speech
    }

    private mutating func request(_ id: String?, now: ContinuousClock.Instant) -> Event? {
        guard let id, !id.isEmpty, seen.insert(id).inserted else { return nil }
        let task = words.trimmingCharacters(in: .whitespacesAndNewlines)
        words = ""
        guard let lastWord, now - lastWord <= .seconds(10), !task.isEmpty, task.count <= 4096 else {
            return .clarify(id)
        }
        return .request(id: id, text: task)
    }
}
