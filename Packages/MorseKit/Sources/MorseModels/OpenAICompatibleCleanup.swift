import Foundation
import MorseModelCore

/// Cleanup through the Chat Completions API: OpenAI, or any server that
/// speaks it (OpenRouter, Gemini, Groq, Ollama or LM Studio on this Mac).
public struct OpenAICompatibleCleanup: Sendable {
    public static let openAI = URL(string: "https://api.openai.com/v1")!

    public let provider: CleanupProvider
    public let baseURL: URL
    public let model: String
    let key: String?
    private let http: any HTTP
    var router: OpenRouterCatalog
    var allowed: @MainActor @Sendable () -> Bool = { true }

    package var usesRouter: Bool { provider.zeroRetention || OpenRouterCatalog.handles(baseURL) }
    private var prepared = false

    package func preparingRoute() async throws -> Self {
        guard await allowed(), !Task.isCancelled else { throw CancellationError() }
        _ = try await router.resolve(model)
        var copy = self
        copy.prepared = true
        return copy
    }

    public var name: String { provider.model(model)?.name ?? model }

    /// `key` can be nil for a server that doesn't need one, like Ollama.
    public init(
        provider: CleanupProvider = .other, baseURL: URL, model: String, key: String?,
        http: any HTTP = URLSession.cleanup
    ) {
        self.provider = provider
        self.baseURL = baseURL
        self.model = model
        self.key = key
        self.http = http
        router = OpenRouterCatalog(http: http)
    }

    package func complete(
        instructions: String, prompt: String, effort: String? = nil, limits: ReplyLimits = .cleanup,
        firstText: @escaping @Sendable () -> Void
    ) async throws -> String {
        var body: [String: Any] = [
            "model": model,
            "messages": [
                ["role": "system", "content": instructions],
                ["role": "user", "content": prompt],
            ],
            // Streamed, so Morse knows when the model starts writing.
            "stream": true,
        ]
        if let effort = effort ?? provider.model(model)?.reasoningEffort { body["reasoning_effort"] = effort }
        if limits.capsOpenAI, provider == .openAI { body["max_completion_tokens"] = limits.tokens }
        // Always on for OpenRouter, never dropped: a model with no
        // zero-retention provider fails and Settings says why.
        if usesRouter {
            if !prepared { _ = try await preparingRoute() }
            guard await allowed(), !Task.isCancelled else { throw CancellationError() }
            body["provider"] = try await router.currentRoute(model).routing
        }
        var headers: [String: String] = [:]
        if let key, !key.isEmpty { headers["Authorization"] = "Bearer \(key)" }

        return try await http.postStreaming(
            endpoint, headers: headers, body: body, limits: limits,
            refine: { status, message in
                guard usesRouter else { return nil }
                if status == 403 { return .refused }
                return Self.zeroRetentionRefusal(status: status, message: message)
            },
            event: Self.event, whole: Self.whole, firstText: firstText)
    }

    /// One streamed chunk: `choices[0].delta.content`, and how it ended.
    static func event(_ json: [String: Any]) throws -> StreamEvent? {
        // An error part-way through: the reply so far can't be trusted.
        if json["error"] is [String: Any] { throw CleanupError.unusable }
        let choice = (json["choices"] as? [[String: Any]])?.first
        let delta = choice?["delta"] as? [String: Any]
        if let refusal = delta?["refusal"] as? String, !refusal.isEmpty { throw CleanupError.refused }
        let finish = choice?["finish_reason"] as? String
        switch finish {
        case "length": throw CleanupError.unusable
        case "content_filter": throw CleanupError.refused
        default: break
        }
        // Groq, OpenRouter and Ollama stream a thinking model's reasoning under one of these.
        let reasoning = ["reasoning", "reasoning_content"].contains { (delta?[$0] as? String)?.isEmpty == false }
        return StreamEvent(text: delta?["content"] as? String ?? "", thinking: reasoning, ended: finish != nil)
    }

    /// A reply sent all at once, by a server that ignored `stream`.
    static func whole(_ reply: [String: Any]) throws -> String {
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

    var endpoint: URL { Self.endpoint(for: baseURL) }

    /// `<base>/chat/completions`, with or without a trailing slash on the base.
    static func endpoint(for baseURL: URL) -> URL {
        var base = baseURL.absoluteString
        while base.hasSuffix("/") { base.removeLast() }
        return URL(string: base + "/chat/completions") ?? baseURL
    }
}
