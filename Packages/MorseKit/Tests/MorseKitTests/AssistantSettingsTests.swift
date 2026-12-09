import Foundation
import MorseCore
import Testing

@testable import MorseModels

/// Stands in for the Keychain.
private final class Keys: KeyStore, @unchecked Sendable {
    // @unchecked: tests only, used from the main actor.
    var keys: [String: String] = [:]
    func key(for account: String) -> String? { keys[account] }
    func setKey(_ key: String?, for account: String) throws { keys[account] = key }
}

@MainActor
@Suite struct AssistantSettingsTests {
    private func fresh() -> (AssistantSettings, Keys) {
        let suite = "morse-assistant-tests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let keys = Keys()
        return (AssistantSettings(defaults: defaults, keys: keys), keys)
    }

    @Test("Off out of the box, with pictures off: nothing is asked of any model")
    func offByDefault() {
        let (settings, _) = fresh()
        #expect(settings.brain == .off && !settings.isOn)
        #expect(!settings.seesPictures)
        #expect(throws: AssistantError.self) { try settings.makeAssistant() }
    }

    @Test("The voice on this Mac is Kokoro until the user picks Phonon, and the pick survives a restart")
    func localVoice() {
        let suite = "morse-assistant-tests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let first = AssistantSettings(defaults: defaults, keys: Keys())
        #expect(first.localVoice == .kokoro)
        first.localVoice = .phonon
        #expect(AssistantSettings(defaults: defaults, keys: Keys()).localVoice == .phonon)
        defaults.set("gone", forKey: "assistantLocalVoice")
        #expect(AssistantSettings(defaults: defaults, keys: Keys()).localVoice == .kokoro)
    }

    @Test("OpenAI uses the key cleanup already saved for OpenAI: one key, one Keychain item")
    func sharesCleanupKey() throws {
        let (settings, keys) = fresh()
        let cleanup = CleanupSettings(
            defaults: UserDefaults(suiteName: "morse-assistant-cleanup-\(UUID())")!, keys: keys)
        cleanup.provider = .openAI
        try cleanup.setKey("sk-openai")
        settings.brain = .cloud
        settings.cloud = .openAI
        #expect(settings.hasKey)
        let assistant = try #require(try settings.makeAssistant() as? OpenAICompatibleAssistant)
        #expect(assistant.key == "sk-openai")
        #expect(assistant.model == "gpt-6-luna")
        #expect(assistant.endpoint.absoluteString == "https://api.openai.com/v1/chat/completions")
        #expect(keys.keys.count == 1)
    }

    @Test("Anthropic uses cleanup's Anthropic key, with Haiku suggested")
    func anthropic() throws {
        let (settings, keys) = fresh()
        keys.keys["anthropic"] = "sk-ant"
        settings.brain = .cloud
        settings.cloud = .anthropic
        let assistant = try #require(try settings.makeAssistant() as? AnthropicAssistant)
        #expect(assistant.model == "claude-haiku-5-5")
    }

    @Test("A cloud model with no key saved isn't set up, and says so")
    func noKey() {
        let (settings, _) = fresh()
        settings.brain = .cloud
        #expect(throws: AssistantError.notSetUp("Add a key for the assistant in Settings.")) {
            try settings.makeAssistant()
        }
    }

    @Test("On this Mac: no key, and only an address on this Mac is accepted")
    func local() throws {
        let (settings, keys) = fresh()
        settings.brain = .local
        let assistant = try #require(try settings.makeAssistant() as? OpenAICompatibleAssistant)
        #expect(assistant.key == nil)
        #expect(assistant.endpoint.absoluteString == "http://127.0.0.1:8080/v1/chat/completions")
        #expect(assistant.model == AssistantSettings.localModel)
        #expect(keys.keys.isEmpty)

        settings.localAddress = "http://192.168.1.20:8080/v1"
        #expect(throws: AssistantError.self) { try settings.makeAssistant() }
        settings.localAddress = "https://example.com/v1"
        #expect(throws: AssistantError.self) { try settings.makeAssistant() }
    }
}
