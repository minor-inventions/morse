import Foundation
import MorseCore
import MorseModels

extension AnthropicCleanup: Cleanup {
    public var allowsBackup: Bool { true }

    public func clean(_ text: String, firstText: @escaping @Sendable () -> Void) async throws -> String {
        try await complete(
            instructions: CleanupPrompt.system, prompt: CleanupPrompt.message(text), firstText: firstText)
    }
}

extension OpenAICompatibleCleanup: Cleanup {
    public func preparedForCleanup(sleeper: any Sleeper) async throws -> Self {
        guard usesRouter else { return self }
        // Bound discovery to half the ordinary backup delay. A slow lookup
        // leaves this take untouched. The shared public GET can warm a later one.
        return try await withTimeout(.milliseconds(500), sleeper) { try await preparingRoute() }
    }

    /// Not for a local runner, on this Mac or another one, where a second
    /// request only queues behind the first. Not for a model that always
    /// thinks without showing it (Gemini), which would get a backup nearly every time.
    public var allowsBackup: Bool {
        provider != .ollama && provider != .lmStudio && !CleanupSettings.isThisMac(baseURL)
            && provider.model(model)?.hiddenThinking != true
    }

    public func clean(_ text: String, firstText: @escaping @Sendable () -> Void) async throws -> String {
        try await complete(
            instructions: CleanupPrompt.system, prompt: CleanupPrompt.message(text), firstText: firstText)
    }
}

struct ChatGPTCleanup: Cleanup {
    let name: String
    let id: UUID
    let providers: ModelProviders
    let allowed: @MainActor @Sendable () -> Bool

    func clean(_ text: String, firstText: @escaping @Sendable () -> Void) async throws -> String {
        try await providers.planText(
            id: id, model: name, instructions: CleanupPrompt.system, prompt: CleanupPrompt.message(text),
            allowed: allowed, firstText: firstText)
    }
}
