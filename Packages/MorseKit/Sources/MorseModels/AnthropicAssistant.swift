import Foundation

/// The assistant through Anthropic's Messages API, with the key cleanup already keeps for
/// Anthropic (docs/adr/0026-the-assistant-s-model-is-a-provider-the-user-pic.md).
public struct AnthropicAssistant: Assistant {
    public let model: String
    private let key: String
    private let http: any HTTP

    public var name: String { CleanupProvider.anthropic.model(model)?.name ?? model }

    public init(model: String, key: String, http: any HTTP = URLSession.cleanup) {
        self.model = model
        self.key = key
        self.http = http
    }

    public func answer(_ question: Question) -> AsyncThrowingStream<String, any Error> {
        http.streamText(
            AnthropicCleanup.endpoint, headers: ["x-api-key": key, "anthropic-version": "2026-10-21"],
            body: body(question), timeout: OpenAICompatibleAssistant.timeout, event: Self.event, whole: Self.whole)
    }

    /// With the tools the question offers (ADR 0043).
    public func events(_ question: Question) -> AsyncThrowingStream<AssistantEvent, any Error> {
        http.streamEvents(
            AnthropicCleanup.endpoint, headers: ["x-api-key": key, "anthropic-version": "2026-10-21"],
            body: body(question), timeout: OpenAICompatibleAssistant.timeout, event: Self.event, whole: Self.whole)
    }

    func body(_ question: Question) -> [String: Any] {
        var content: [[String: Any]] = []
        if let picture = AssistantPrompt.picture(question) {
            content.append([
                "type": "image",
                "source": ["type": "base64", "media_type": "image/jpeg", "data": picture.base64EncodedString()],
            ])
        }
        content.append(["type": "text", "text": AssistantPrompt.said(question)])
        var body: [String: Any] = [
            "model": model,
            // A spoken answer is a few sentences; this only stops a runaway one. A page for
            // the canvas needs more.
            "max_tokens": question.available.contains(where: \.longAnswers) ? 4096 : 1024,
            // Cached: the frozen prompt, then the conversation so far, then what's new (ADR 0040).
            "system": [["type": "text", "text": AssistantPrompt.prompt(question), "cache_control": Self.cache]],
            "messages": Self.history(question) + [["role": "user", "content": content]] + Self.round(question),
            "stream": true,
        ]
        // Before the system prompt in the cached prefix, in the registry's fixed order.
        let tools = question.tools
        if !tools.isEmpty {
            body["tools"] = tools.map { ["name": $0.name, "description": $0.description, "input_schema": $0.schema] }
        }
        // Fast to the first word: the listed models' cleanup settings (low effort, no thinking).
        if let listed = CleanupProvider.anthropic.model(model) {
            if let effort = listed.effort { body["output_config"] = ["effort": effort] }
            if let thinking = listed.thinking { body["thinking"] = ["type": thinking] }
        }
        return body
    }

    static let cache = ["type": "ephemeral"]

    /// The earlier exchanges, with a cache breakpoint after the last one, so the next
    /// question reads them from the cache (ADR 0040).
    static func history(_ question: Question) -> [[String: Any]] {
        var messages = AssistantPrompt.history(question)
        guard let last = messages.indices.last, let text = messages[last]["content"] as? String else { return messages }
        messages[last]["content"] = [["type": "text", "text": text, "cache_control": cache]]
        return messages
    }

    /// The tool round as Anthropic has it: the brain's text and `tool_use` blocks, then a
    /// user message of `tool_result`s, one per call.
    static func round(_ question: Question) -> [[String: Any]] {
        guard let round = question.round, !round.calls.isEmpty else { return [] }
        var said: [[String: Any]] = round.text.isEmpty ? [] : [["type": "text", "text": round.text]]
        said += round.calls.map { call in
            let input = (try? JSONSerialization.jsonObject(with: Data(call.arguments.utf8))) as? [String: Any]
            return ["type": "tool_use", "id": call.id, "name": call.name, "input": input ?? [:]]
        }
        let results = zip(round.calls, round.results).map { call, result in
            ["type": "tool_result", "tool_use_id": call.id, "content": result]
        }
        return [["role": "assistant", "content": said], ["role": "user", "content": results]]
    }

    @Sendable static func event(_ json: [String: Any]) throws -> StreamEvent? {
        switch json["type"] as? String {
        case "content_block_start":
            let block = json["content_block"] as? [String: Any]
            guard block?["type"] as? String == "tool_use", let index = json["index"] as? Int else { return nil }
            return StreamEvent(
                tools: [.start(index: index, id: block?["id"] as? String ?? "", name: block?["name"] as? String ?? "")])
        case "content_block_delta":
            let delta = json["delta"] as? [String: Any]
            if delta?["type"] as? String == "input_json_delta", let index = json["index"] as? Int {
                return StreamEvent(tools: [.arguments(index: index, delta?["partial_json"] as? String ?? "")])
            }
            guard delta?["type"] as? String == "text_delta" else { return nil }
            return StreamEvent(text: delta?["text"] as? String ?? "")
        case "message_delta":
            if (json["delta"] as? [String: Any])?["stop_reason"] as? String == "refusal" {
                throw AssistantError.refused
            }
            return nil
        case "message_stop":
            return StreamEvent(ended: true)
        case "error":
            let kind = (json["error"] as? [String: Any])?["type"] as? String
            throw kind == "overloaded_error" || kind == "rate_limit_error" ? AssistantError.busy : .cutOff
        default:
            return nil
        }
    }

    @Sendable static func whole(_ reply: [String: Any]) throws -> String {
        if reply["stop_reason"] as? String == "refusal" { throw AssistantError.refused }
        let blocks = reply["content"] as? [[String: Any]] ?? []
        return blocks.filter { $0["type"] as? String == "text" }.compactMap { $0["text"] as? String }.joined()
    }
}
