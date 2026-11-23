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

    /// Why cleanup can't run with these settings, or nil if it can.
    private func reason(_ settings: CleanupSettings) -> CleanupError? {
        (settings.makeCleanup() as? Unavailable)?.reason
    }

    @Test("Cleanup is off out of the box, so dictation never builds a cleanup model")
    func offByDefault() throws {
        let (settings, _, _) = fresh()
        #expect(settings.enabled == false)
        settings.provider = .anthropic
        settings.anthropicModel = "claude-haiku-5-5"
        try settings.setKey("sk-ant-123")
        #expect(settings.forDictation == nil)
    }

    @Test("Switched on, dictation gets the chosen model")
    func onUsesChoice() throws {
        let (settings, _, _) = fresh()
        settings.enabled = true
        settings.provider = .anthropic
        settings.anthropicModel = "claude-haiku-5-5"
        try settings.setKey("sk-ant-123")
        #expect(settings.forDictation is AnthropicCleanup)
    }

    @Test("Switched on with nothing picked: the popover asks for a key, nothing is sent")
    func onWithNothingPicked() {
        let (settings, _, _) = fresh()
        settings.enabled = true
        #expect((settings.forDictation as? Unavailable)?.reason == .noKey)
    }

    @Test("The switch survives a restart")
    func switchPersists() {
        let (settings, defaults, keys) = fresh()
        settings.enabled = true
        #expect(CleanupSettings(defaults: defaults, keys: keys).enabled)
    }

    @Test("Out of the box nothing is picked, so nothing is sent and the popover asks for a key")
    func nothingPicked() {
        let (settings, _, _) = fresh()
        #expect(settings.provider == nil)
        #expect(settings.anthropicModel == nil)
        #expect(settings.openAIModel == "")
        #expect(settings.baseURL == "")
        #expect(reason(settings) == .noKey)
    }

    @Test("Anthropic needs a model and a key, then uses them")
    func anthropic() throws {
        let (settings, _, _) = fresh()
        settings.provider = .anthropic
        #expect(reason(settings) == .noModel)
        settings.anthropicModel = "claude-sonnet-5-5"
        #expect(reason(settings) == .noKey)
        try settings.setKey(" sk-ant-123 \n")
        let cleanup = try #require(settings.makeCleanup() as? AnthropicCleanup)
        #expect(cleanup.model == .claudeSonnet)
        #expect(settings.hasKey)
    }

    @Test("Ollama on this Mac needs no key; OpenAI does")
    func keyOnlyWhereNeeded() throws {
        let (settings, _, _) = fresh()
        settings.provider = .openAICompatible
        settings.baseURL = "https://api.openai.com/v1"
        settings.openAIModel = "gpt-6-luna"
        #expect(reason(settings) == .noKey)

        settings.baseURL = "http://localhost:11434/v1"
        settings.openAIModel = "llama3.2"
        let cleanup = try #require(settings.makeCleanup() as? OpenAICompatibleCleanup)
        #expect(cleanup.model == "llama3.2")
        #expect(cleanup.baseURL.absoluteString == "http://localhost:11434/v1")
        #expect(settings.destination == "the server on this Mac")
    }

    @Test(
        "Plain http only goes to this Mac; other addresses must be https",
        arguments: [
            "http://192.168.1.20:11434/v1", "http://studio.local:11434/v1", "http://example.com/v1", "not a url",
        ]
    )
    func httpOnlyLocally(address: String) throws {
        let (settings, _, _) = fresh()
        settings.provider = .openAICompatible
        settings.openAIModel = "llama3.2"
        settings.baseURL = address
        try settings.setKey("sk-123")
        #expect(reason(settings) == .badAddress)
    }

    @Test("Another Mac on the network isn't \"this Mac\", so it needs a key")
    func dotLocalIsNotThisMac() {
        let (settings, _, _) = fresh()
        settings.provider = .openAICompatible
        settings.baseURL = "https://studio.local/v1"
        settings.openAIModel = "llama3.2"
        #expect(settings.needsKey)
        #expect(settings.destination == "studio.local")
    }

    @Test("A key saved for one server is never sent to another")
    func keyPerServer() throws {
        let (settings, _, _) = fresh()
        settings.provider = .openAICompatible
        settings.openAIModel = "gpt-6-luna"
        settings.baseURL = "https://api.openai.com/v1"
        try settings.setKey("sk-openai")
        #expect(settings.hasKey)

        settings.baseURL = "https://openrouter.ai/api/v1"
        #expect(!settings.hasKey)
        #expect(reason(settings) == .noKey)

        settings.baseURL = "http://localhost:11434/v1"
        let local = try #require(settings.makeCleanup() as? OpenAICompatibleCleanup)
        #expect(local.key == nil)
    }

    @Test("Choices survive a restart; the key never goes in preferences")
    func persistence() throws {
        let (settings, defaults, keys) = fresh()
        settings.provider = .anthropic
        settings.anthropicModel = "claude-haiku-5-5"
        try settings.setKey("sk-secret-value")

        let again = CleanupSettings(defaults: defaults, keys: keys)
        #expect(again.provider == .anthropic)
        #expect(again.anthropicModel == "claude-haiku-5-5")
        #expect(again.hasKey)
        let saved = defaults.dictionaryRepresentation().values.map { "\($0)" }.joined()
        #expect(!saved.contains("sk-secret-value"))
    }

    @Test("Leaving the key field empty never deletes a saved key", arguments: ["", "   ", "\n"])
    func blankKeepsKey(typed: String) throws {
        let (settings, _, keys) = fresh()
        settings.provider = .anthropic
        settings.anthropicModel = "claude-haiku-5-5"
        try settings.setKey("sk-ant-123")
        try settings.setKey(typed)
        #expect(settings.hasKey)
        #expect(keys.keys["anthropic"] == "sk-ant-123")
    }

    @Test("Removing the key turns cleanup off again")
    func removeKey() throws {
        let (settings, _, _) = fresh()
        settings.provider = .anthropic
        settings.anthropicModel = "claude-haiku-5-5"
        try settings.setKey("sk-ant-123")
        try settings.removeKey()
        #expect(!settings.hasKey)
        #expect(reason(settings) == .noKey)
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
