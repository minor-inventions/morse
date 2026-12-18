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
    private var userTranscript: String?
    private var outputSinceInput = false
    private var incomplete = false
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
        case (.openAI, "session.output_transcript.delta"):
            outputSinceInput = true
            return nil
        case (.openAI, "session.input_transcript.delta"):
            guard let text = json["delta"] as? String, !text.isEmpty else { return nil }
            // Output can overlap the caller. A fragment of speech from the model
            // never proves that the preceding user words belong to another turn.
            if let lastWord, outputSinceInput || now - lastWord > .seconds(3) {
                incomplete = true
            }
            outputSinceInput = false
            return hear(text, now: now)
        case (.google, "output.transcript.start"):
            guard json["source"] as? String == "user", let id = json["transcript_id"] as? String else { return nil }
            resetWords()
            userTranscript = id
            return nil
        case (.google, "output.transcript.stop"):
            if json["transcript_id"] as? String == userTranscript { userTranscript = nil }
            return nil
        case (.google, "output.transcript.delta"):
            guard let userTranscript, json["transcript_id"] as? String == userTranscript,
                let text = json["text"] as? String, !text.isEmpty
            else { return nil }
            // Interrupt on the first words, but never execute an interim transcript.
            incomplete = json["transcription_type"] as? String != "final"
            return incomplete ? .speech : hear(text, now: now)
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

    private mutating func resetWords() {
        words = ""
        lastWord = nil
        outputSinceInput = false
        incomplete = false
    }

    private mutating func hear(_ text: String, now: ContinuousClock.Instant) -> Event {
        lastWord = now
        words += text
        return .speech
    }

    private mutating func request(_ id: String?, now: ContinuousClock.Instant) -> Event? {
        guard let id, !id.isEmpty, seen.insert(id).inserted else { return nil }
        let task = words.trimmingCharacters(in: .whitespacesAndNewlines)
        defer { resetWords() }
        guard !incomplete, let lastWord, now - lastWord <= .seconds(10), !task.isEmpty, task.count <= 4096 else {
            return .clarify(id)
        }
        return .request(id: id, text: task)
    }
}
