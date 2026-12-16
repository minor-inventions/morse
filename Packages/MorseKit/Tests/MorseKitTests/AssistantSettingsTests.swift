import Foundation
import MorseCore
import Testing

@testable import MorseModels

@MainActor
@Suite struct AssistantSettingsTests {
    private let test = ProviderFixture()
    private var settings: AssistantSettings { test.providers.assistant }

    @Test("Off out of the box, with pictures off: nothing is asked of any model")
    func offByDefault() {
        #expect(settings.brain == .off && !settings.isOn)
        #expect(!settings.seesPictures)
        #expect(throws: AssistantError.self) { try settings.makeAssistant() }
    }

    @Test("Turning off the assistant releases Ask, preserves the last model and leaves cleanup alone")
    func pauseAndResume() throws {
        let providers = test.providers
        try providers.saveKey("fixture", for: .api(.openAI))
        let choice = ModelSelection(connection: .openAI, modelID: "my-picked-model")
        try #require(providers.select(choice))
        try #require(
            providers.selectCleanup(.openAI, model: "cleanup", address: providers.cleanup.address(for: .openAI)))
        let revision = settings.selectionRevision
        settings.pause()
        #expect(!settings.isOn && settings.selection == nil && settings.selectionRevision != revision)
        #expect(throws: AssistantError.self) { try settings.makeAssistant() }
        let reopened = test.reopen()
        #expect(!reopened.assistant.isOn && reopened.assistant.selection == nil)
        #expect(reopened.cleanup.enabled && reopened.cleanup.model == "cleanup")
        let saved = try #require(reopened.assistant.pausedSelection)
        #expect(saved == choice)
        try #require(reopened.select(saved))
        #expect(reopened.assistant.isOn && reopened.assistant.selection == choice)
        reopened.assistant.pause()
        try reopened.saveKey(nil, for: .api(.openAI))
        #expect(!reopened.select(saved) && !reopened.assistant.isOn)
    }

    @Test("The voice on this Mac is Kokoro, and a saved voice that's gone (Phonon) reads back as Kokoro")
    func localVoice() {
        #expect(settings.localVoice == .kokoro)
        test.defaults.set("phonon", forKey: "assistantLocalVoice")
        #expect(test.reopen().assistant.localVoice == .kokoro)
        test.defaults.set("gone", forKey: "assistantLocalVoice")
        #expect(test.reopen().assistant.localVoice == .kokoro)
    }

    @Test(
        "A saved CLI brain or the Fish Audio voice, both gone, reopens off, even with an OpenAI key",
        arguments: ["codex", "claudeCode", "antigravity", "paused.codex"])
    func legacyBrain(_ saved: String) throws {
        try test.providers.saveKey("sk-openai", for: .api(.openAI))
        test.defaults.set(saved, forKey: "assistantBrain")
        test.defaults.set(saved.replacingOccurrences(of: "paused.", with: ""), forKey: "assistantCloud")
        test.defaults.set("fishAudio", forKey: "assistantVoice")
        let reopened = test.reopen().assistant
        #expect(reopened.brain == .off && !reopened.isOn)
        #expect(reopened.pausedSelection == nil)
        #expect(reopened.cloud == .openAI)
        #expect(reopened.localVoice == .kokoro)
    }

    @Test("OpenAI uses the key cleanup already saved for OpenAI: one key, one Keychain item")
    func sharesCleanupKey() throws {
        test.providers.cleanup.provider = .openAI
        try test.providers.saveKey("sk-openai", for: .api(.openAI))
        settings.brain = .cloud
        settings.cloud = .openAI
        let assistant = try #require(try settings.makeAssistant() as? OpenAICompatibleAssistant)
        #expect(assistant.key == "sk-openai")
        #expect(assistant.model == "gpt-6-luna")
        #expect(assistant.endpoint.absoluteString == "https://api.openai.com/v1/chat/completions")
        #expect(test.keys.accounts == ["openai-compatible:api.openai.com"])
    }

    @Test("Anthropic uses cleanup's Anthropic key, with Haiku suggested")
    func anthropic() throws {
        try test.providers.saveKey("sk-ant", for: .api(.anthropic))
        settings.brain = .cloud
        settings.cloud = .anthropic
        let assistant = try #require(try settings.makeAssistant() as? AnthropicAssistant)
        #expect(assistant.model == "claude-haiku-5-5")
    }

    @Test("A cloud model with no key saved isn't set up, and says so")
    func noKey() {
        settings.brain = .cloud
        #expect(throws: AssistantError.notSetUp("Add a key for the assistant in Settings.")) {
            try settings.makeAssistant()
        }
    }

    @Test("On this Mac: no key, and only an address on this Mac is accepted")
    func local() throws {
        settings.brain = .local
        let assistant = try #require(try settings.makeAssistant() as? OpenAICompatibleAssistant)
        #expect(assistant.key == nil)
        #expect(assistant.endpoint.absoluteString == "http://127.0.0.1:8080/v1/chat/completions")
        #expect(assistant.model == AssistantSettings.localModel)
        #expect(test.keys.accounts.isEmpty)

        settings.localAddress = "http://192.168.1.20:8080/v1"
        #expect(throws: AssistantError.self) { try settings.makeAssistant() }
        settings.localAddress = "https://example.com/v1"
        #expect(throws: AssistantError.self) { try settings.makeAssistant() }
    }
}
