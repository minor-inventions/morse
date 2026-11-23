import Foundation
import Testing

@testable import MorseModels

/// Stands in for the Keychain.
private final class FakeKeys: KeyStore, @unchecked Sendable {
    // @unchecked: tests only, used from the main actor.
    var keys: [String: String] = [:]
    func key(for account: String) -> String? { keys[account] }
    func setKey(_ key: String?, for account: String) throws { keys[account] = key }
}

@MainActor
@Suite struct CleanupSettingsTests {
    private func fresh() -> (CleanupSettings, UserDefaults, FakeKeys) {
        let suite = "morse-cleanup-tests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let keys = FakeKeys()
        return (CleanupSettings(defaults: defaults, keys: keys), defaults, keys)
    }

    @Test("Out of the box: Anthropic's fastest model, no key, so no cleanup")
    func defaults() {
        let (settings, _, _) = fresh()
        #expect(settings.provider == .anthropic)
        #expect(settings.anthropicModel == "claude-haiku-5-5")
        #expect(settings.openAIModel == "gpt-6-luna")
        #expect(settings.baseURL == "https://api.openai.com/v1")
        #expect(settings.makeCleanup() == nil)
    }

    @Test("With a key, cleanup uses the chosen provider and model")
    func withKey() throws {
        let (settings, _, _) = fresh()
        try settings.setKey(" sk-ant-123 \n", for: .anthropic)
        settings.anthropicModel = "claude-sonnet-5-5"
        let cleanup = try #require(settings.makeCleanup() as? AnthropicCleanup)
        #expect(cleanup.model == .claudeSonnet)
        #expect(settings.hasKey(for: .anthropic))
    }

    @Test("Ollama on this Mac needs no key; OpenAI does")
    func keyOnlyWhereNeeded() throws {
        let (settings, _, _) = fresh()
        settings.provider = .openAICompatible
        #expect(settings.makeCleanup() == nil)

        settings.baseURL = "http://localhost:11434/v1"
        settings.openAIModel = "llama3.2"
        let cleanup = try #require(settings.makeCleanup() as? OpenAICompatibleCleanup)
        #expect(cleanup.model == "llama3.2")
        #expect(cleanup.baseURL.absoluteString == "http://localhost:11434/v1")
    }

    @Test("Choices survive a restart; the key never goes in preferences")
    func persistence() throws {
        let (settings, defaults, keys) = fresh()
        settings.provider = .openAICompatible
        settings.openAIModel = "gpt-6.1-terra"
        try settings.setKey("sk-secret-value", for: .openAICompatible)

        let again = CleanupSettings(defaults: defaults, keys: keys)
        #expect(again.provider == .openAICompatible)
        #expect(again.openAIModel == "gpt-6.1-terra")
        #expect(again.hasKey(for: .openAICompatible))
        let saved = defaults.dictionaryRepresentation().values.map { "\($0)" }.joined()
        #expect(!saved.contains("sk-secret-value"))
    }

    @Test("Removing the key turns cleanup off again")
    func removeKey() throws {
        let (settings, _, _) = fresh()
        try settings.setKey("sk-ant-123", for: .anthropic)
        try settings.removeKey(for: .anthropic)
        #expect(!settings.hasKey(for: .anthropic))
        #expect(settings.makeCleanup() == nil)
    }
}

/// The real Keychain, under a test-only service name. Skipped on CI, whose
/// runners have no unlocked login keychain.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["CI"] == nil))
struct KeychainTests {
    @Test("A key saved in the Keychain reads back, and can be removed")
    func roundTrip() throws {
        let keychain = Keychain(service: "fyi.savi.morse.tests-\(UUID().uuidString)")
        #expect(keychain.key(for: "anthropic") == nil)
        try keychain.setKey("sk-one", for: "anthropic")
        try keychain.setKey("sk-two", for: "anthropic")
        #expect(keychain.key(for: "anthropic") == "sk-two")
        #expect(keychain.contains("anthropic"))
        try keychain.setKey(nil, for: "anthropic")
        #expect(keychain.key(for: "anthropic") == nil)
        #expect(!keychain.contains("anthropic"))
    }
}
