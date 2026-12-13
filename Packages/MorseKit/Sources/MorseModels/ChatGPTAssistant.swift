import Foundation

/// The user's ChatGPT plan uses the Responses API. It has no access to an API key
/// and offers no actions. The caller owns the conversation and interruption.
struct ChatGPTAssistant: Assistant {
    let name: String
    let id: UUID
    let accounts: ChatGPTAccounts
    let http: any HTTP

    func answer(_ question: Question) -> AsyncThrowingStream<String, any Error> {
        AsyncThrowingStream { output in
            let reading = Task {
                do {
                    try await accounts.withAccess(to: id) { token in
                        try await stream(question, token: token, output: output)
                    }
                    output.finish()
                } catch let error as ChatGPTError {
                    output.finish(throwing: AssistantError.notSetUp(error.localizedDescription))
                } catch let error as URLError {
                    output.finish(throwing: AssistantError(CleanupError(error)))
                } catch {
                    output.finish(throwing: error)
                }
            }
            output.onTermination = { _ in reading.cancel() }
        }
    }

    private func stream(
        _ question: Question, token: String, output: AsyncThrowingStream<String, any Error>.Continuation
    ) async throws {
        let request = try request(question, token: token)
        let (lines, response) = try await http.lines(request)
        guard response.statusCode == 200 else {
            var body = Data()
            for try await line in lines { body.append(contentsOf: line.utf8) }
            try await accounts.reject(id, request: request, status: response.statusCode, body: body)
        }
        for try await line in lines {
            try Task.checkCancellation()
            guard line.hasPrefix("data:") else { continue }
            let payload = Data(line.dropFirst(5).utf8)
            guard let event = try? JSONDecoder().decode(Event.self, from: payload) else {
                throw AssistantError.cutOff
            }
            switch event.type {
            case "response.output_text.delta":
                if let delta = event.delta, !delta.isEmpty { output.yield(delta) }
            case "response.completed":
                return
            case "response.refusal.delta", "response.refusal.done": throw AssistantError.refused
            case "response.failed", "error":
                try await accounts.reject(id, request: request, body: payload)
            case "response.incomplete": throw AssistantError.cutOff
            default: continue
            }
        }
        // The Responses contract requires an explicit completion event.
        throw AssistantError.cutOff
    }

    private struct Event: Decodable {
        let type: String
        let delta: String?
    }

    func request(_ question: Question, token: String) throws -> URLRequest {
        var content = [["type": "input_text", "text": AssistantPrompt.said(question)]]
        if let picture = AssistantPrompt.picture(question) {
            content.append([
                "type": "input_image", "image_url": "data:image/jpeg;base64,\(picture.base64EncodedString())",
            ])
        }
        var input = AssistantPrompt.history(question)
        input.append(["role": "user", "content": content])
        return try URLSession.request(
            OpenAICompatibleCleanup.openAI.appending(path: "responses"),
            headers: ["Authorization": "Bearer \(token)"],
            body: [
                "model": name, "instructions": AssistantPrompt.prompt(question),
                "input": input, "store": false, "stream": true,
            ], timeout: OpenAICompatibleAssistant.timeout)
    }

}

extension ChatGPTAccounts {
    /// Responses errors can arrive before the stream or inside a failed terminal event.
    /// Never show the service's raw message. It may contain part of the question.
    func reject(_ id: UUID, request: URLRequest, status: Int? = nil, body: Data) async throws -> Never {
        let event = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any]
        let response = event?["response"] as? [String: Any] ?? event
        let error = response?["error"] as? [String: Any] ?? response
        switch error?["code"] as? String {
        case "subscription_sharing_usage_limit_exceeded":
            try await pause(id, for: request)
            throw ChatGPTError.usageLimit
        case "subscription_sharing_usage_unavailable", "subscription_sharing_user_unavailable":
            throw ChatGPTError.unavailable
        case "subscription_sharing_user_not_eligible", "chatpass_v2_scope_not_authorized",
            "chatpass_v2_invalid_authorization_context":
            throw ChatGPTError.permission
        case "subscription_sharing_unsupported_capability":
            throw AssistantError.notSetUp("This request isn’t supported by the selected ChatGPT model.")
        default: break
        }
        guard let status else { throw AssistantError.cutOff }
        let failure: AssistantError =
            switch status {
            case 401: .notSetUp("Check your ChatGPT sign-in in Assistant settings.")
            case 403: .notSetUp("This ChatGPT account or workspace didn’t allow plan access.")
            case 400, 404: .badModel
            case 429: .busy
            default: .server(status)
            }
        throw failure
    }
}
