import Foundation
import MorseCore
import Testing

@testable import MorseDictation
@testable import MorseModels

@MainActor
@Suite struct ProviderAccountsTests {
    private let test = ProviderFixture()

    @Test("One OpenAI key, one Keychain item, and nothing uses it until cleanup is chosen")
    func oneKey() throws {
        let settings = test.providers
        try settings.saveKey("sk-openai", for: .api(.openAI))
        #expect(test.keys.accounts == ["openai-compatible:api.openai.com"])
        #expect(settings.usedFor(.api(.openAI)).isEmpty && !settings.cleanup.enabled)
        let address = settings.cleanup.address(for: .openAI)
        #expect(settings.selectCleanup(.openAI, model: CleanupModel.gptLuna.id, address: address))
        #expect((settings.cleanup.forDictation as? OpenAICompatibleCleanup)?.key == "sk-openai")
    }

    @Test(
        "Assistant choices saved by an earlier version turn nothing on and stay as they were",
        arguments: ["cloud", "openRouter", "claudeCLI", "macCommands", "paused.cloud"])
    func savedAssistant(_ brain: String) throws {
        let saved = [
            "assistantBrain": brain, "assistantCloud": "anthropic", "assistantOpenAIModel": "gpt-6.1-terra",
            "assistantLocalAddress": "http://127.0.0.1:8080/v1",
        ]
        for (key, value) in saved { test.defaults.set(value, forKey: key) }
        try test.providers.saveKey("sk-ant", for: .api(.anthropic))
        let settings = test.reopen()
        #expect(!settings.cleanup.enabled && settings.cleanup.source == nil)
        #expect(settings.cleanup.forDictation == nil)
        #expect(settings.hasKey(.api(.anthropic)) && settings.usedFor(.api(.anthropic)).isEmpty)
        for (key, value) in saved { #expect(test.defaults.string(forKey: key) == value) }
    }
}
