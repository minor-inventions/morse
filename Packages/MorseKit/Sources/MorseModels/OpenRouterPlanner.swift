import Foundation

struct OpenRouterPlanner: Planner {
    let model: String
    let key: String
    let http: any HTTP
    let catalog: OpenRouterCatalog
    let effort: ThinkingEffort?
    var patience: Duration { Planners.patience(for: effort) }
    var provider: String { CleanupProvider.openRouter.name }

    func warm() async -> Duration? {
        _ = try? await catalog.resolve(model, for: .assistant)
        return nil
    }

    func plan(_ turn: PlannerTurn) -> AsyncThrowingStream<String, any Error> {
        AsyncThrowingStream { output in
            let task = Task {
                do {
                    let row = try await catalog.resolve(model, for: .assistant)
                    try Task.checkCancellation()
                    let stream = http.streamText(
                        OpenAICompatibleCleanup.endpoint(for: OpenRouterCatalog.base),
                        headers: ["Authorization": "Bearer " + key], body: body(turn, row: row),
                        timeout: Planners.timeout(for: effort), requireStop: true, cache: turn.cache, event: Self.event,
                        whole: Self.whole)
                    for try await text in stream { output.yield(text) }
                    output.finish()
                } catch let error as CleanupError {
                    output.finish(throwing: AssistantError(error))
                } catch {
                    output.finish(throwing: error)
                }
            }
            output.onTermination = { _ in task.cancel() }
        }
    }

    func body(_ turn: PlannerTurn, row: OpenRouterCatalog.Route) -> [String: Any] {
        var content: [[String: Any]] = [["type": "text", "text": turn.text]]
        if let frame = turn.frame {
            content.append([
                "type": "image_url", "image_url": ["url": "data:image/jpeg;base64," + frame.base64EncodedString()],
            ])
        }
        var messages: [[String: Any]] = [["role": "system", "content": turn.instructions]]
        messages += turn.messages(content, textType: "text")
        var body: [String: Any] = ["model": model, "provider": row.routing, "messages": messages, "stream": true]
        if let effort, row.model.efforts.contains(effort) { body["reasoning"] = ["effort": effort.rawValue] }
        return body
    }

    private static func checkRefusal(_ json: [String: Any]) throws {
        if (json["error"] as? [String: Any])?["code"] as? Int == 403
            || (json["choices"] as? [[String: Any]])?.first?["finish_reason"] as? String == "content_filter"
        {
            throw AssistantError.refused
        }
    }

    private static func firstIndex(_ value: Any?) -> Bool {
        guard let index = value as? NSNumber else { return false }
        return CFGetTypeID(index) != CFBooleanGetTypeID() && index == 0
    }

    static func event(_ json: [String: Any]) throws -> StreamEvent? {
        try checkRefusal(json)
        guard json["error"] == nil || json["error"] is NSNull,
            let choices = json["choices"] as? [[String: Any]]
        else { throw AssistantError.cutOff }
        if choices.isEmpty, let usage = json["usage"] as? [String: Any] {
            guard let prompt = usage["prompt_tokens"] as? Int else { return nil }
            let cached = (usage["prompt_tokens_details"] as? [String: Any])?["cached_tokens"] as? Int ?? 0
            return StreamEvent(cache: TokenCounts(prompt: prompt, cached: cached))
        }
        guard choices.count == 1, let choice = choices.first,
            choice["index"] == nil || firstIndex(choice["index"]),
            let delta = choice["delta"] as? [String: Any],
            delta["content"] == nil || delta["content"] is NSNull || delta["content"] is String,
            choice["finish_reason"] == nil || choice["finish_reason"] is NSNull
                || choice["finish_reason"] as? String == "stop"
        else { throw AssistantError.cutOff }
        return try OpenAICompatibleCleanup.event(json)
    }

    static func whole(_ json: [String: Any]) throws -> String {
        try checkRefusal(json)
        guard let choices = json["choices"] as? [[String: Any]], choices.count == 1,
            choices.first?["finish_reason"] as? String == "stop", json["error"] == nil || json["error"] is NSNull
        else { throw AssistantError.cutOff }
        return try OpenAICompatibleCleanup.whole(json)
    }
}
