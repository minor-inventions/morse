import Foundation
import Testing

@testable import MorseDictation
@testable import MorseModels

@MainActor
@Suite struct CleanupSettingsTests {
    private let test = ProviderFixture()
    private var settings: CleanupSettings { test.providers.cleanup }

    /// Why cleanup can't run with these settings, or nil if it can.
    private func reason(_ settings: CleanupSettings) -> CleanupError? {
        (settings.makeCleanup() as? Unavailable)?.reason
    }

    @Test("Cleanup is off out of the box, so dictation never builds a cleanup model")
    func offByDefault() throws {
        #expect(settings.enabled == false)
        settings.provider = .anthropic
        settings.model = "claude-haiku-5-5"
        try test.providers.saveKey("sk-ant-123", for: .api(.anthropic))
        #expect(settings.forDictation == nil)
    }

    @Test("Switched on, dictation gets the chosen model")
    func onUsesChoice() throws {
        settings.enabled = true
        settings.provider = .anthropic
        settings.model = "claude-haiku-5-5"
        try test.providers.saveKey("sk-ant-123", for: .api(.anthropic))
        #expect(settings.forDictation is AnthropicCleanup)
    }

    @Test("The switch survives a restart")
    func switchPersists() {
        settings.enabled = true
        #expect(test.reopen().cleanup.enabled)
    }

    @Test("Out of the box nothing is picked, so nothing is sent and the popover asks for a key")
    func nothingPicked() {
        #expect(settings.provider == nil)
        #expect(settings.model == "")
        #expect(settings.address == "")
        #expect(reason(settings) == .noKey)
        #expect(settings.forDictation == nil)
        settings.enabled = true
        #expect((settings.forDictation as? Unavailable)?.reason == .noKey)
    }

    @Test("Anthropic needs a model and a key, then uses them")
    func anthropic() throws {
        settings.provider = .anthropic
        #expect(reason(settings) == .noModel)
        settings.model = "claude-sonnet-5-5"
        #expect(reason(settings) == .noKey)
        try test.providers.saveKey(" sk-ant-123 \n", for: .api(.anthropic))
        let cleanup = try #require(settings.makeCleanup() as? AnthropicCleanup)
        #expect(cleanup.model == .claudeSonnet)
        #expect(test.providers.hasKey(.api(.anthropic)))
    }

    @Test("Ollama on this Mac needs no key; OpenAI does")
    func keyOnlyWhereNeeded() throws {
        settings.provider = .other
        settings.address = "https://api.openai.com/v1"
        settings.model = "gpt-6-luna"
        #expect(reason(settings) == .noKey)

        settings.address = "http://localhost:11434/v1"
        settings.model = "llama3.2"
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
        settings.provider = .other
        settings.model = "llama3.2"
        settings.address = address
        #expect(throws: CleanupError.badAddress) { try test.providers.saveKey("sk-123", for: .api(.other)) }
        #expect(test.keys.accounts.isEmpty)
        #expect(reason(settings) == .badAddress)
    }

    @Test("Another Mac on the network isn't \"this Mac\", so it needs a key")
    func dotLocalIsNotThisMac() {
        settings.provider = .other
        settings.address = "https://studio.local/v1"
        settings.model = "llama3.2"
        #expect(settings.needsKey)
        #expect(settings.destination == "studio.local")
    }

    @Test("A key saved for one server is never sent to another")
    func keyPerServer() throws {
        settings.provider = .other
        settings.model = "gpt-6-luna"
        settings.address = "https://api.openai.com/v1"
        try test.providers.saveKey("sk-openai", for: .api(.other))
        #expect(test.providers.hasKey(.api(.other)))

        settings.address = "https://openrouter.ai/api/v1"
        #expect(!test.providers.hasKey(.api(.other)))
        #expect(reason(settings) == .noKey)

        settings.address = "http://localhost:11434/v1"
        let local = try #require(settings.makeCleanup() as? OpenAICompatibleCleanup)
        #expect(local.key == nil)
    }

    @Test("Choices survive a restart; the key never goes in preferences")
    func persistence() throws {
        settings.provider = .anthropic
        settings.model = "claude-haiku-5-5"
        try test.providers.saveKey("sk-secret-value", for: .api(.anthropic))

        let again = test.reopen().cleanup
        #expect(again.provider == .anthropic)
        #expect(again.model == "claude-haiku-5-5")
        #expect(again.makeCleanup() is AnthropicCleanup)
        let saved = test.defaults.dictionaryRepresentation().values.map { "\($0)" }.joined()
        #expect(!saved.contains("sk-secret-value"))
    }

    @Test("Leaving the key field empty never deletes a saved key", arguments: ["", "   ", "\n"])
    func blankKeepsKey(typed: String) throws {
        settings.provider = .anthropic
        settings.model = "claude-haiku-5-5"
        try test.providers.saveKey("sk-ant-123", for: .api(.anthropic))
        let revision = test.providers.credentialRevision
        #expect(throws: CleanupError.badAddress) { try test.providers.saveKey(typed, for: .api(.anthropic)) }
        #expect(test.providers.credentialRevision == revision)
        #expect(test.providers.hasKey(.api(.anthropic)))
        #expect(test.keys.key(for: "anthropic") == "sk-ant-123")
    }

    @Test("Removing the key turns cleanup off again")
    func removeKey() throws {
        settings.provider = .anthropic
        settings.model = "claude-haiku-5-5"
        try test.providers.saveKey("sk-ant-123", for: .api(.anthropic))
        try test.providers.saveKey(nil, for: .api(.anthropic))
        #expect(!test.providers.hasKey(.api(.anthropic)))
        #expect(reason(settings) == .noKey)
    }
}

@MainActor
@Suite struct CleanupPresetTests {
    private let test = ProviderFixture()
    private var settings: CleanupSettings { test.providers.cleanup }

    @Test("The launch set: Anthropic, OpenAI, OpenRouter, Gemini, Groq, Ollama, LM Studio, and any other server")
    func launchSet() {
        #expect(
            CleanupProvider.all.map(\.id) == [
                "anthropic", "openai", "openrouter", "gemini", "groq", "ollama", "lmstudio", "openAICompatible",
            ])
        #expect(Set(CleanupProvider.all.map(\.id)).count == CleanupProvider.all.count)
    }

    @Test("Cloud presets use https at a fixed address; local runners use this Mac and can change it")
    func addresses() {
        for preset in CleanupProvider.all where preset != .other {
            let address = try! #require(preset.address)
            if preset == .ollama || preset == .lmStudio {
                #expect(CleanupSettings.isThisMac(address))
                #expect(preset.editableAddress)
            } else {
                #expect(address.scheme == "https")
                #expect(!preset.editableAddress)
            }
        }
    }

    @Test(
        "A cloud preset needs a model and a key before anything is sent",
        arguments: [CleanupProvider.openAI, .openRouter, .gemini, .groq])
    func cloudNeedsKey(preset: CleanupProvider) throws {
        settings.provider = preset
        #expect(settings.needsKey)
        #expect((settings.makeCleanup() as? Unavailable)?.reason == .noModel)
        settings.model = "some-model"
        #expect((settings.makeCleanup() as? Unavailable)?.reason == .noKey)
        try test.providers.saveKey("sk-123", for: .api(preset))
        let cleanup = try #require(settings.makeCleanup() as? OpenAICompatibleCleanup)
        #expect(cleanup.provider == preset)
        #expect(cleanup.baseURL == preset.address)
        #expect(settings.destination == preset.name)
        #expect(test.keys.key(for: "openai-compatible:\(preset.address!.host()!)") == "sk-123")
    }

    @Test("The pill names a slow cleanup by its preset, or by the server's host")
    func shownName() {
        #expect(settings.shownName == nil)
        settings.provider = .groq
        #expect(settings.shownName == "Groq")
        settings.provider = .ollama
        #expect(settings.shownName == "Ollama")
        settings.provider = .other
        settings.address = "http://localhost:11434/v1"
        #expect(settings.shownName == "Ollama")
        settings.address = "https://studio.local/v1"
        #expect(settings.shownName == "studio.local")
        settings.address = "not a url"
        #expect(settings.shownName == nil)
    }

    @Test("Cloud addresses can't be changed, so a key can't be sent elsewhere")
    func cloudAddressFixed() {
        settings.provider = .groq
        settings.address = "https://evil.example/v1"
        #expect(settings.address == "https://api.groq.com/openai/v1")
    }

    @Test(
        "Ollama and LM Studio need no key, and their address can be changed",
        arguments: [
            CleanupProvider.ollama, .lmStudio,
        ])
    func localRunners(preset: CleanupProvider) throws {
        settings.provider = preset
        settings.model = "qwen"
        #expect(!settings.needsKey)
        let cleanup = try #require(settings.makeCleanup() as? OpenAICompatibleCleanup)
        #expect(cleanup.key == nil)
        #expect(settings.destination == "the server on this Mac")

        settings.address = "http://127.0.0.1:9999/v1"
        #expect(try #require(settings.makeCleanup() as? OpenAICompatibleCleanup).baseURL.port == 9999)
        settings.address = "http://studio.local:11434/v1"
        #expect((settings.makeCleanup() as? Unavailable)?.reason == .badAddress)
    }

    @Test("Each provider keeps its own model")
    func modelPerProvider() {
        settings.provider = .openAI
        settings.model = "gpt-6-luna"
        settings.provider = .groq
        #expect(settings.model == "")
        settings.model = "openai/gpt-oss-20b"
        settings.provider = .openAI
        #expect(settings.model == "gpt-6-luna")
    }

    @Test("Only Gemini carries the free-tier line; only OpenRouter asks for zero retention")
    func notes() {
        #expect(CleanupProvider.gemini.note?.contains("free-tier") == true)
        #expect(CleanupProvider.gemini.note?.contains("paid key") == true)
        #expect(CleanupProvider.all.filter(\.zeroRetention) == [.openRouter])
        #expect(CleanupProvider.openRouter.note?.contains("zero data retention") == true)
    }

    @Test(
        "Settings from before the presets carry over, and keys still match",
        arguments: [
            ("https://api.openai.com/v1", "openai"), ("https://openrouter.ai/api/v1", "openrouter"),
            ("http://localhost:11434/v1", "ollama"), ("http://localhost:1234/v1", "lmstudio"),
            ("https://my.server.dev/v1", "openAICompatible"),
        ])
    func migration(address: String, expected: String) throws {
        let seed = [
            "cleanupProvider": "openAICompatible", "cleanupBaseURL": address, "cleanupOpenAIModel": "m-1",
            "cleanupAnthropicModel": "claude-haiku-5-5",
        ]
        for (key, value) in seed { test.defaults.set(value, forKey: key) }
        #expect(settings.provider?.id == expected)
        #expect(settings.model == "m-1")
        #expect(URL(string: settings.address)?.host() == URL(string: address)?.host())
        #expect(test.defaults.string(forKey: "cleanupBaseURL") == nil)

        let host = URL(string: address)!.host()!
        try test.keys.setKey("sk-old", for: "openai-compatible:\(host)")
        #expect((settings.makeCleanup() as? OpenAICompatibleCleanup)?.key == "sk-old" || !settings.needsKey)

        settings.provider = .anthropic
        #expect(settings.model == "claude-haiku-5-5")
        #expect(test.reopen().cleanup.provider == .anthropic)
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
