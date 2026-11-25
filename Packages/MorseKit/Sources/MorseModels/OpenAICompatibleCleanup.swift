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

        let reply: [String: Any]
        do {
            reply = try await http.postJSON(endpoint, headers: headers, body: body)
        } catch CleanupError.badModel where provider.zeroRetention {
            throw CleanupError.noZeroRetention
        } catch CleanupError.server(503) where provider.zeroRetention {
            // OpenRouter: "no available model provider that meets your routing requirements".
            throw CleanupError.noZeroRetention
        }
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
