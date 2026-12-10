import Foundation

/// The assistant through the Chat Completions API: OpenAI, or a server on this Mac that
/// speaks it (LM Studio, Ollama, `mlx_vlm.server`, llama.cpp), per
/// docs/adr/0026-the-assistant-s-model-is-a-provider-the-user-pic.md. The screen goes as
/// text, and as one image when pictures are on.
public struct OpenAICompatibleAssistant: Assistant {
    public let baseURL: URL
    public let model: String
    /// For the voice's "I couldn't reach …": "OpenAI", "the server on this Mac".
    public let provider: String
    /// `reasoning_effort`, only for models known to take it (OpenAI's): other servers may refuse it.
    let reasoningEffort: String?
    let key: String?
    private let http: any HTTP

    public var name: String { model }

    /// `key` is nil for a server on this Mac that doesn't need one.
    public init(
        baseURL: URL, model: String, key: String?, provider: String, reasoningEffort: String? = nil,
        http: any HTTP = URLSession.cleanup
    ) {
        self.baseURL = baseURL
        self.model = model
        self.key = key
        self.provider = provider
        self.reasoningEffort = reasoningEffort
        self.http = http
    }

    /// A local model reads a screenshot for a few seconds before its first word (2.5 s for
    /// Qwen3-VL-4B on an M4 Pro, docs/research/assistant.md), so the wait for the first
    /// byte is longer than cleanup's.
    static let timeout: TimeInterval = 30

    public func answer(_ question: Question) -> AsyncThrowingStream<String, any Error> {
        http.streamText(
            endpoint, headers: headers, body: body(question), timeout: Self.timeout, event: Self.event,
            whole: Self.whole)
    }

    /// With the tools the question offers (ADR 0043).
    public func events(_ question: Question) -> AsyncThrowingStream<AssistantEvent, any Error> {
        http.streamEvents(
            endpoint, headers: headers, body: body(question), timeout: Self.timeout, event: Self.event,
            whole: Self.whole)
    }

    var headers: [String: String] {
        guard let key, !key.isEmpty else { return [:] }
        return ["Authorization": "Bearer \(key)"]
    }

    func body(_ question: Question) -> [String: Any] {
        let text = AssistantPrompt.said(question)
        var content: Any = text
        if let picture = AssistantPrompt.picture(question) {
            content = [
                ["type": "text", "text": text],
                [
                    "type": "image_url",
                    "image_url": ["url": "data:image/jpeg;base64,\(picture.base64EncodedString())"],
                ],
            ]
        }
        var body: [String: Any] = [
            "model": model,
            // The same prefix every turn, which servers reuse on their own (ADR 0040).
            "messages": [["role": "system", "content": AssistantPrompt.prompt(question)]]
                + AssistantPrompt.history(question) + [["role": "user", "content": content]]
                + AssistantPrompt.toolMessages(question),
            "stream": true,
        ]
        if let reasoningEffort { body["reasoning_effort"] = reasoningEffort }
        let tools = question.tools
        if !tools.isEmpty {
            body["tools"] = tools.map {
                [
                    "type": "function",
                    "function": ["name": $0.name, "description": $0.description, "parameters": $0.schema],
                ]
            }
        }
        return body
    }

    /// One streamed chunk: `choices[0].delta.content`. Reasoning text isn't spoken.
    @Sendable static func event(_ json: [String: Any]) throws -> StreamEvent? {
        if json["error"] is [String: Any] { throw AssistantError.cutOff }
        let choice = (json["choices"] as? [[String: Any]])?.first
        let delta = choice?["delta"] as? [String: Any]
        if let refusal = delta?["refusal"] as? String, !refusal.isEmpty { throw AssistantError.refused }
        let finish = choice?["finish_reason"] as? String
        if finish == "content_filter" { throw AssistantError.refused }
        let tools = (delta?["tool_calls"] as? [[String: Any]] ?? []).flatMap { call -> [ToolPiece] in
            let index = call["index"] as? Int ?? 0
            let function = call["function"] as? [String: Any]
            var pieces: [ToolPiece] = []
            let id = call["id"] as? String ?? ""
            let name = function?["name"] as? String ?? ""
            if !id.isEmpty || !name.isEmpty { pieces.append(.start(index: index, id: id, name: name)) }
            if let arguments = function?["arguments"] as? String, !arguments.isEmpty {
                pieces.append(.arguments(index: index, arguments))
            }
            return pieces
        }
        return StreamEvent(text: delta?["content"] as? String ?? "", ended: finish != nil, tools: tools)
    }

    /// A reply sent all at once.
    @Sendable static func whole(_ reply: [String: Any]) throws -> String {
        let message = ((reply["choices"] as? [[String: Any]])?.first)?["message"] as? [String: Any]
        if message?["refusal"] is String { throw AssistantError.refused }
        return message?["content"] as? String ?? ""
    }

    /// `<base>/chat/completions`, with or without a trailing slash on the base.
    var endpoint: URL {
        var base = baseURL.absoluteString
        while base.hasSuffix("/") { base.removeLast() }
        return URL(string: base + "/chat/completions") ?? baseURL
    }
}
