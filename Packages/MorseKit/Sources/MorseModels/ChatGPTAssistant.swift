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
                        let request = try request(question, token: token)
                        try await http.planResponse(request) { output.yield($0) }
                    }
                    output.finish()
                } catch let error as ChatGPTError {
                    output.finish(throwing: AssistantError.notSetUp(error.localizedDescription))
                } catch {
                    output.finish(throwing: error)
                }
            }
            output.onTermination = { _ in reading.cancel() }
        }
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

extension HTTP {
    /// Share the stream parser. The calling task supplies its own instructions and input.
    /// `reject` turns an error status (nil inside the stream) and its body into the error to
    /// throw: the plan's, unless the request went with an API key. `separateParts` starts
    /// each output part (a model's preamble, then its answer) on a new line, where the
    /// service would join them with nothing between.
    func planResponse(
        _ request: URLRequest,
        reject: (_ status: Int?, _ body: Data) throws -> Never = { try ChatGPTError.reject(status: $0, body: $1) },
        separateParts: Bool = false,
        text: (String) -> Void
    ) async throws {
        let (lines, response) = try await self.lines(request)
        guard response.statusCode == 200 else {
            var body = Data()
            for try await line in lines { body.append(contentsOf: line.utf8) }
            try Task.checkCancellation()
            try reject(response.statusCode, body)
        }
        var part: [Int]?
        for try await line in lines {
            try Task.checkCancellation()
            guard line.hasPrefix("data:") else { continue }
            let payload = Data(line.dropFirst(5).utf8)
            guard let event = (try? JSONSerialization.jsonObject(with: payload)) as? [String: Any],
                let type = event["type"] as? String
            else { throw AssistantError.cutOff }
            switch type {
            case "response.output_text.delta":
                guard let delta = event["delta"] as? String else { throw AssistantError.cutOff }
                let here = [event["output_index"] as? Int ?? 0, event["content_index"] as? Int ?? 0]
                if separateParts, let part, part != here { text("\n") }
                part = here
                if !delta.isEmpty { text(delta) }
            case "response.completed":
                return
            case "response.refusal.delta", "response.refusal.done": throw AssistantError.refused
            case "response.failed", "error":
                try reject(nil, payload)
            case "response.incomplete": throw AssistantError.cutOff
            default: continue
            }
        }
        // Cancellation can end the line stream without throwing.
        try Task.checkCancellation()
        throw AssistantError.cutOff
    }
}

extension ChatGPTError {
    /// Responses errors can arrive before the stream or inside a failed terminal event.
    /// Never show the service's raw message. It may contain part of the question.
    static func reject(status: Int? = nil, body: Data) throws -> Never {
        let event = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any]
        let response = event?["response"] as? [String: Any] ?? event
        let error = response?["error"] as? [String: Any] ?? response
        switch error?["code"] as? String {
        case "subscription_sharing_usage_limit_exceeded":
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
        // In the middle of a reply: classified as a key's would be (a limit is busy, not cut off).
        guard let status else { throw ResponsesPlanner.streamFailure(body) }
        let failure: AssistantError =
            switch status {
            case 401: .notSetUp("Check your ChatGPT sign-in in Settings.")
            case 403: .notSetUp("This ChatGPT account or workspace didn’t allow plan access.")
            case 400, 404: .badModel
            case 429: .busy
            default: .server(status)
            }
        throw failure
    }
}
