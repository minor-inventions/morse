import Foundation
import MorseModelCore

/// Cleanup with a Claude model through Anthropic's Messages API.
public struct AnthropicCleanup: Sendable {
    public static let endpoint = URL(string: "https://api.anthropic.com/v1/messages")!

    public let model: CleanupModel
    private let key: String
    private let http: any HTTP

    public var name: String { model.name }

    public init(model: CleanupModel, key: String, http: any HTTP = URLSession.cleanup) {
        self.model = model
        self.key = key
        self.http = http
    }

    package func complete(
        instructions: String, prompt: String, limits: ReplyLimits = .cleanup,
        firstText: @escaping @Sendable () -> Void
    ) async throws -> String {
        var body: [String: Any] = [
            "model": model.id,
            "max_tokens": limits.tokens,
            "system": instructions,
            "messages": [["role": "user", "content": prompt]],
            // Streamed, so Morse knows when the model starts writing.
            "stream": true,
        ]
        if let effort = model.effort { body["output_config"] = ["effort": effort] }
        if let thinking = model.thinking { body["thinking"] = ["type": thinking] }

        return try await http.postStreaming(
            Self.endpoint, headers: ["x-api-key": key, "anthropic-version": "2026-10-21"], body: body, limits: limits,
            event: Self.event, whole: Self.whole, firstText: firstText)
    }

    /// One server-sent event: text deltas, how the message stopped, or an error.
    static func event(_ json: [String: Any]) throws -> StreamEvent? {
        switch json["type"] as? String {
        case "content_block_delta":
            let delta = json["delta"] as? [String: Any]
            switch delta?["type"] as? String {
            case "text_delta": return StreamEvent(text: delta?["text"] as? String ?? "")
            case "thinking_delta": return StreamEvent(thinking: true)
            default: return nil
            }
        case "message_delta":
            try stop((json["delta"] as? [String: Any])?["stop_reason"] as? String)
            return nil
        case "message_stop":
            return StreamEvent(ended: true)
        case "error":
            let kind = (json["error"] as? [String: Any])?["type"] as? String
            throw kind == "overloaded_error" || kind == "rate_limit_error" ? CleanupError.busy : .unusable
        default:
            return nil
        }
    }

    /// A reply sent all at once.
    static func whole(_ reply: [String: Any]) throws -> String {
        try stop(reply["stop_reason"] as? String)
        let blocks = reply["content"] as? [[String: Any]] ?? []
        return blocks.filter { $0["type"] as? String == "text" }.compactMap { $0["text"] as? String }.joined()
    }

    private static func stop(_ reason: String?) throws {
        switch reason {
        case "refusal": throw CleanupError.refused
        case "max_tokens", "model_context_window_exceeded": throw CleanupError.unusable
        default: break
        }
    }
}
