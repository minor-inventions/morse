import Foundation

/// One text-only request on a user-authorized plan. No Codex session, tools or assistant context.
struct ChatGPTCleanup: Cleanup {
    let name: String
    let id: UUID
    let accounts: ChatGPTAccounts
    let http: any HTTP
    let allowed: @MainActor @Sendable () -> Bool

    func clean(_ text: String, firstText: @escaping @Sendable () -> Void) async throws -> String {
        do {
            return try await accounts.withAccess(to: id) { token in
                let request = try URLSession.request(
                    OpenAICompatibleCleanup.openAI.appending(path: "responses"),
                    headers: ["Authorization": "Bearer \(token)"],
                    body: [
                        "model": name, "instructions": CleanupPrompt.system,
                        "input": [["role": "user", "content": CleanupPrompt.message(text)]],
                        "store": false, "stream": true,
                    ])
                // The user may have switched providers or entered a password field
                // while the account was renewing its credential.
                guard await allowed(), !Task.isCancelled else { throw CancellationError() }
                var reply = ""
                try await http.planResponse(request) { delta in
                    if reply.isEmpty { firstText() }
                    reply += delta
                }
                try Task.checkCancellation()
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
