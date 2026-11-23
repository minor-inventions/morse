import Foundation

/// Cleanup through the Chat Completions API: OpenAI, or any server that
/// speaks it (OpenRouter, Ollama on this Mac at http://localhost:11434/v1).
public struct OpenAICompatibleCleanup: Cleanup {
    public static let openAI = URL(string: "https://api.openai.com/v1")!

    public let baseURL: URL
    public let model: String
    private let key: String?
    private let http: any HTTP

    public var name: String { CleanupModel(id: model)?.name ?? model }

    /// `key` can be nil for a server that doesn't need one, like Ollama.
    public init(baseURL: URL, model: String, key: String?, http: any HTTP = URLSession.shared) {
        self.baseURL = baseURL
        self.model = model
        self.key = key
        self.http = http
    }

    public func clean(_ text: String) async throws -> String {
        var body: [String: Any] = [
            "model": model,
            "messages": [
                ["role": "system", "content": CleanupPrompt.system],
                ["role": "user", "content": CleanupPrompt.message(text)],
            ],
        ]
        if let effort = CleanupModel(id: model)?.reasoningEffort { body["reasoning_effort"] = effort }
        var headers: [String: String] = [:]
        if let key, !key.isEmpty { headers["Authorization"] = "Bearer \(key)" }

        let reply = try await http.postJSON(endpoint, headers: headers, body: body)
        let choice = (reply["choices"] as? [[String: Any]])?.first
        if choice?["finish_reason"] as? String == "length" { throw CleanupError.unusable }
        let message = choice?["message"] as? [String: Any]
        if message?["refusal"] is String { throw CleanupError.refused }
        return message?["content"] as? String ?? ""
    }

    /// `<base>/chat/completions`, with or without a trailing slash on the base.
    var endpoint: URL {
        var base = baseURL.absoluteString
        while base.hasSuffix("/") { base.removeLast() }
        return URL(string: base + "/chat/completions") ?? baseURL
    }
}
