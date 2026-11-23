import Foundation

/// Cleanup with a Claude model through Anthropic's Messages API.
public struct AnthropicCleanup: Cleanup {
    public static let endpoint = URL(string: "https://api.anthropic.com/v1/messages")!

    public let model: CleanupModel
    private let key: String
    private let http: any HTTP

    public var name: String { model.name }

    public init(model: CleanupModel, key: String, http: any HTTP = URLSession.shared) {
        self.model = model
        self.key = key
        self.http = http
    }

    public func clean(_ text: String) async throws -> String {
        var body: [String: Any] = [
            "model": model.id,
            "max_tokens": 4096,
            "system": CleanupPrompt.system,
            "messages": [["role": "user", "content": CleanupPrompt.message(text)]],
        ]
        if let effort = model.effort { body["output_config"] = ["effort": effort] }
        if let thinking = model.thinking { body["thinking"] = ["type": thinking] }

        let reply = try await http.postJSON(
            Self.endpoint, headers: ["x-api-key": key, "anthropic-version": "2026-10-21"], body: body)
        switch reply["stop_reason"] as? String {
        case "refusal": throw CleanupError.refused
        case "max_tokens": throw CleanupError.unusable
        default: break
        }
        let blocks = reply["content"] as? [[String: Any]] ?? []
        return blocks.filter { $0["type"] as? String == "text" }.compactMap { $0["text"] as? String }.joined()
    }
}
