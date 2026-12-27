import Foundation
import MorseCore
import Testing

@testable import MorseModels

@MainActor
@Suite struct AssistantSettingsTests {
    private let test = ProviderFixture()
    private var settings: AssistantSettings { test.providers.assistant }

    @Test("Off out of the box: nothing is asked of any model")
    func offByDefault() {
        #expect(settings.brain == .off && !settings.isOn)
        #expect(throws: AssistantError.self) { try settings.makePlanner() }
    }

    @Test("Mac commands are an explicit choice and stay paused after a restart")
    func macCommands() {
        test.defaults.set("macCommands", forKey: "assistantBrain")
        let enabled = test.reopen().assistant
        #expect(enabled.isOn)
        #expect(enabled.selection == nil && enabled.connection == nil)
        #expect(throws: AssistantError.self) { try enabled.makePlanner() }
        enabled.pause()
        #expect(!enabled.isOn && !test.reopen().assistant.isOn)
        #expect(test.reopen().assistant.macCommandsPaused)
    }

    @Test("A previous account never becomes the destination of Mac commands")
    func localAfterAccount() {
        test.defaults.set("claudeCLI", forKey: "assistantCloud")
        settings.brain = .macCommands
        let reopened = test.reopen().assistant
        #expect(reopened.isOn && reopened.selectedItem == nil && reopened.selection == nil)
        reopened.pause()
        #expect(!test.reopen().assistant.isOn)
    }

    @Test("Turning off the assistant stops Do it, preserves the last model and leaves cleanup alone")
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
        #expect(throws: AssistantError.self) { try settings.makePlanner() }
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
    }

    @Test("OpenAI uses the key cleanup already saved for OpenAI: one key, one Keychain item")
    func sharesCleanupKey() throws {
        test.providers.cleanup.provider = .openAI
        test.providers.cleanup.model = CleanupModel.gptLuna.id
        try test.providers.saveKey("sk-openai", for: .api(.openAI))
        settings.brain = .cloud
        settings.cloud = .openAI
        let planner = try #require(try settings.makePlanner() as? ResponsesPlanner)
        #expect(planner.key == "sk-openai")
        #expect(planner.model == "gpt-6.1-terra")
        #expect(test.providers.cleanup.model == CleanupModel.gptLuna.id)
        #expect(test.keys.accounts == ["openai-compatible:api.openai.com"])
    }

    @Test("Anthropic uses cleanup's Anthropic key, with Haiku suggested")
    func anthropic() throws {
        try test.providers.saveKey("sk-ant", for: .api(.anthropic))
        settings.brain = .cloud
        settings.cloud = .anthropic
        let planner = try #require(try settings.makePlanner() as? AnthropicPlanner)
        #expect(planner.model == "claude-haiku-5-5" && planner.key == "sk-ant")
    }

    @Test("A cloud model with no key saved isn't set up, and says so")
    func noKey() {
        settings.brain = .cloud
        #expect(throws: AssistantError.notSetUp("Add a key for the assistant in Settings.")) {
            try settings.makePlanner()
        }
    }

    @Test(
        "A saved server on this Mac or downloaded model, which can't plan, reopens off and keeps its preferences",
        arguments: ["local", "onDevice", "paused.local", "paused.onDevice"])
    func cutLocalBrain(_ saved: String) throws {
        try test.providers.saveKey("sk-openai", for: .api(.openAI))
        test.defaults.set(saved, forKey: "assistantBrain")
        test.defaults.set("http://127.0.0.1:8080/v1", forKey: "assistantLocalAddress")
        test.defaults.set("qwen", forKey: "assistantLocalModel")
        let reopened = test.reopen().assistant
        #expect(reopened.brain == .off && !reopened.isOn)
        #expect(reopened.selection == nil && reopened.pausedSelection == nil)
        #expect(throws: AssistantError.self) { try reopened.makePlanner() }
        #expect(test.defaults.string(forKey: "assistantBrain") == saved)
        #expect(test.defaults.string(forKey: "assistantLocalModel") == "qwen")
        #expect(test.defaults.string(forKey: "assistantLocalAddress") == "http://127.0.0.1:8080/v1")
    }
}

extension ResponsesPlanner {
    /// The API key it sends, or nil for a ChatGPT plan.
    var key: String? {
        if case .key(let key) = access { return key }
        return nil
    }
}
