import Foundation

/// Cleanup through the Chat Completions API: OpenAI, or any server that
/// speaks it (OpenRouter, Gemini, Groq, Ollama or LM Studio on this Mac).
public struct OpenAICompatibleCleanup: Cleanup {
    public static let openAI = URL(string: "https://api.openai.com/v1")!

    public let provider: CleanupProvider
    public let baseURL: URL
    public let model: String
    let key: String?
    private let http: any HTTP

    public var name: String { provider.model(model)?.name ?? model }

    /// `key` can be nil for a server that doesn't need one, like Ollama.
    public init(
        provider: CleanupProvider = .other, baseURL: URL, model: String, key: String?,
        http: any HTTP = URLSession.shared
    ) {
        self.provider = provider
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
        if let effort = provider.model(model)?.reasoningEffort { body["reasoning_effort"] = effort }
        // Always on for OpenRouter, never dropped: a model with no
        // zero-retention provider fails and Settings says why.
        if provider.zeroRetention { body["provider"] = ["zdr": true] }
        var headers: [String: String] = [:]
        if let key, !key.isEmpty { headers["Authorization"] = "Bearer \(key)" }

        let reply = try await http.postJSON(endpoint, headers: headers, body: body) { status, message in
            provider.zeroRetention ? Self.zeroRetentionRefusal(status: status, message: message) : nil
        }
        let choice = (reply["choices"] as? [[String: Any]])?.first
        if choice?["finish_reason"] as? String == "length" { throw CleanupError.unusable }
        let message = choice?["message"] as? [String: Any]
        if message?["refusal"] is String { throw CleanupError.refused }
        return message?["content"] as? String ?? ""
    }

    /// OpenRouter turning a request down because no provider serves the model
    /// under zero data retention. Its docs don't give the exact reply, so this
    /// goes by the message; a plain outage or an unknown model stays what it is.
    static func zeroRetentionRefusal(status: Int, message: String) -> CleanupError? {
        guard status == 404 || status == 503 else { return nil }
        let message = message.lowercased()
        let clues = ["zdr", "data retention", "data policy", "routing requirements", "no endpoints"]
        return clues.contains(where: message.contains) ? .noZeroRetention : nil
    }

    /// `<base>/chat/completions`, with or without a trailing slash on the base.
    var endpoint: URL {
        var base = baseURL.absoluteString
        while base.hasSuffix("/") { base.removeLast() }
        return URL(string: base + "/chat/completions") ?? baseURL
    }
}
