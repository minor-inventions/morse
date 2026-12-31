import Foundation
import MorseChatGPT
import MorseModelCore

/// One text-only request on a user-authorized plan. No Codex session, tools or assistant context.
extension ModelProviders {
    package func planText(
        id: UUID, model: String, instructions: String, prompt: String,
        effort: String? = nil, limits: ReplyLimits = .cleanup,
        allowed: @escaping @MainActor @Sendable () -> Bool, firstText: @escaping @Sendable () -> Void
    ) async throws -> String {
        do {
            return try await chatGPT.withAccess(to: id) { token in
                var body: [String: Any] = [
                    "model": model, "instructions": instructions,
                    "input": [["role": "user", "content": prompt]],
                    "store": false, "stream": true,
                ]
                if let effort { body["reasoning"] = ["effort": effort] }
                let request = try URLSession.request(
                    OpenAICompatibleCleanup.openAI.appending(path: "responses"),
                    headers: ["Authorization": "Bearer \(token)"], body: body, timeout: limits.quiet)
                // The user may have switched providers or entered a password field
                // while the account was renewing its credential.
                guard await allowed(), !Task.isCancelled else { throw CancellationError() }
                var reply = ""
                try await http.planResponse(request) { delta in
                    if reply.isEmpty { firstText() }
                    // Keep reading to the end, so a plan's own errors still arrive, but keep no more of it.
                    if reply.utf8.count <= limits.bytes { reply += delta }
                }
                try Task.checkCancellation()
                guard reply.utf8.count <= limits.bytes else { throw CleanupError.unusable }
                let cleaned = reply.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !cleaned.isEmpty else { throw CleanupError.unusable }
                return cleaned
            }
        } catch ChatGPTError.usageLimit {
            throw CleanupError.planLimit
        } catch ChatGPTError.unavailable {
            throw CleanupError.unreachable
        } catch is ChatGPTError {
            throw CleanupError.planAccess
        } catch let error as AssistantError {
            let reason: CleanupError =
                switch error {
                case .badModel: .badModel
                case .notSetUp, .badKey: .planAccess
                case .offline: .offline
                case .busy: .busy
                case .refused: .refused
                case .timeout: .timeout
                case .unreachable: .unreachable
                case .cutOff: .unusable
                case .server(let status): .server(status)
                }
            throw reason
        }
    }
}
