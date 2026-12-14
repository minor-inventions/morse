import Foundation
import Testing

@testable import MorseModels

@MainActor
@Suite struct ProviderSettingsTests {
    let defaults = UserDefaults(suiteName: "provider-tests-\(UUID())")!
    let keys = ProviderTestKeys()

    @Test("Adding and browsing leave the conversation alone. A switch publishes one complete destination.")
    func independentChoices() throws {
        let assistant = AssistantSettings(
            defaults: defaults, keys: keys,
            http: ProviderTestHTTP { _ in
                Issue.record("Browsing contacted a provider")
                throw URLError(.badURL)
            })
        let cleanup = CleanupSettings(defaults: defaults, keys: keys)
        let settings = ProviderSettings(assistant: assistant, cleanup: cleanup)
        var changes: [ModelSelection?] = []
        assistant.onSelectionChange = { _ in changes.append(assistant.selection) }
        try settings.saveKey("one", for: .api(.openAI))
        try settings.saveKey("two", for: .api(.anthropic))
        #expect(settings.configured.count == 2)
        #expect(changes.isEmpty && !assistant.isOn && !cleanup.enabled)
        let first = ModelSelection(connection: .openAI, modelID: "manual")
        let second = ModelSelection(connection: .anthropic, modelID: "other")
        #expect(settings.select(first))
        #expect(settings.select(second))
        #expect(settings.select(first))
        #expect(changes == [first, second, first])
        let restored = AssistantSettings(defaults: defaults, keys: keys)
        #expect(restored.selection == first)
        #expect(restored.model(for: .anthropic) == second.modelID)
        #expect(!cleanup.enabled && cleanup.provider == nil)
    }
}

extension ProviderSettingsTests {
    @Test("Rejection, repair and removal are scoped to the shared account")
    func sharedItem() async throws {
        let assistant = AssistantSettings(
            defaults: defaults, keys: keys,
            http: ProviderTestHTTP { request in
                #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer old")
                return (401, "{}")
            })
        let cleanup = CleanupSettings(defaults: defaults, keys: keys)
        let settings = ProviderSettings(assistant: assistant, cleanup: cleanup)
        let api = ProviderItem.api(.openAI)
        try settings.saveKey("old", for: api)
        try settings.saveKey("keep", for: .api(.anthropic))
        let choice = ModelSelection(connection: .openAI, modelID: "custom")
        #expect(settings.select(choice))
        #expect(settings.selectCleanup(.openAI, model: "cleanup", address: cleanup.address(for: .openAI)))
        #expect(settings.usedFor(api) == ["Assistant", "Cleanup"])
        await #expect(throws: AssistantError.badKey) { try await settings.load(.openAI) }
        #expect(settings.problem(api) == "Key rejected")
        #expect(!settings.canUse(choice) && !settings.canUse(.openAI))
        try settings.saveKey("new", for: api)
        #expect(settings.problem(api) == nil && assistant.hasKey && cleanup.hasKey)
        #expect((try assistant.makeAssistant() as? OpenAICompatibleAssistant)?.key == "new")
        try settings.saveKey(nil, for: api)
        #expect(!assistant.hasKey && !cleanup.hasKey)
        #expect(!settings.select(choice))
        #expect(assistant.selection == choice && cleanup.provider == .openAI)
        #expect(settings.hasKey(.api(.anthropic)))
    }

    @Test("An unavailable catalog leaves a working model and account alone")
    func offline() async throws {
        let assistant = AssistantSettings(
            defaults: defaults, keys: keys,
            http: ProviderTestHTTP { _ in
                throw URLError(.notConnectedToInternet)
            })
        let settings = ProviderSettings(assistant: assistant, cleanup: CleanupSettings(defaults: defaults, keys: keys))
        try settings.saveKey("one", for: .api(.openAI))
        let choice = ModelSelection(connection: .openAI, modelID: "custom")
        #expect(settings.select(choice))
        let revision = assistant.selectionRevision
        await #expect(throws: AssistantError.self) { try await settings.load(.openAI) }
        #expect(settings.canUse(choice))
        #expect(assistant.selectionRevision == revision)
        #expect(assistant.selection == choice && assistant.hasKey)
    }

    @Test("A custom address cannot borrow the previous server’s key or change an open choice")
    func serverIsolation() throws {
        let assistant = AssistantSettings(defaults: defaults, keys: keys)
        let cleanup = CleanupSettings(defaults: defaults, keys: keys)
        let settings = ProviderSettings(assistant: assistant, cleanup: cleanup)
        let original = "https://example.org/v1"
        cleanup.setAddress(original, for: .other)
        try settings.saveKey("first", for: .api(.other))
        cleanup.setAddress("https://example.com/v1", for: .other)
        #expect(!settings.canUse(.other))
        try settings.saveKey("second", for: .api(.other))
        #expect(!settings.selectCleanup(.other, model: "model", address: original))
        #expect(ProviderSettings.local(original) == nil)
        #expect(!cleanup.enabled && assistant.selection == nil)
    }
}

extension ProviderSettingsTests {
    @Test("Checking an agent only makes models available. A late reply cannot undo disconnect.")
    func agentCheck() async throws {
        let assistant = AssistantSettings(defaults: defaults, keys: keys)
        let settings = ProviderSettings(assistant: assistant, cleanup: CleanupSettings(defaults: defaults, keys: keys))
        let agent = ModelSelection(connection: .claudeCode, modelID: "first")
        let first = ProviderModel(id: "first", name: "First")
        #expect(!settings.select(agent))
        #expect(settings.status(.claudeCode) == "Uses login on this Mac")
        try await settings.load(.claudeCode) { [first] }
        #expect(!assistant.isOn)
        #expect(settings.status(.claudeCode) == "Signed in")
        #expect(settings.select(agent))
        let revision = assistant.selectionRevision
        try await settings.load(.claudeCode) { [first] }
        #expect(assistant.selectionRevision == revision)
        try await settings.load(.claudeCode) { [ProviderModel(id: "second", name: "Second")] }
        #expect(!assistant.isOn && assistant.selectionRevision == revision + 1)
        #expect(!settings.canUse(agent))
        #expect(settings.problem(.claudeCode) == "Model unavailable")
        await #expect(throws: CancellationError.self) {
            try await settings.load(.claudeCode) {
                settings.disconnect(.claudeCode)
                return [first]
            }
        }
        #expect(!settings.canUse(agent))
        #expect(!assistant.isOn && !settings.configured.contains(.claudeCode))
    }

    @Test("A rejected agent model stays unavailable until an explicit refresh confirms it")
    func rejectedModel() async throws {
        let assistant = AssistantSettings(defaults: defaults, keys: keys)
        let settings = ProviderSettings(assistant: assistant, cleanup: CleanupSettings(defaults: defaults, keys: keys))
        let choice = ModelSelection(connection: .claudeCode, modelID: "retired")
        let catalog = [ProviderModel(id: "retired", name: "Retired")]
        try await settings.load(.claudeCode) { catalog }
        #expect(settings.select(choice))
        settings.answerFailed(.badModel, for: assistant.selectionRevision)
        #expect(!settings.select(choice) && !assistant.isOn)
        try await settings.load(.claudeCode) { catalog }
        #expect(settings.select(choice))
    }

    @Test("A timeout cannot restore the catalog of a signed-out agent")
    func signedOutAgent() async throws {
        let assistant = AssistantSettings(defaults: defaults, keys: keys)
        let settings = ProviderSettings(assistant: assistant, cleanup: CleanupSettings(defaults: defaults, keys: keys))
        let choice = ModelSelection(connection: .claudeCode, modelID: "one")
        let catalog = [ProviderModel(id: "one", name: "One")]
        try await settings.load(.claudeCode) { catalog }
        #expect(settings.select(choice))
        await #expect(throws: ClaudeCodeError.signIn) {
            try await settings.load(.claudeCode) { throw ClaudeCodeError.signIn }
        }
        #expect(settings.problem(.claudeCode) == "Sign in again")
        await #expect(throws: AssistantError.offline) {
            try await settings.load(.claudeCode) { throw AssistantError.offline }
        }
        #expect(!settings.select(choice))
        try await settings.load(.claudeCode) { catalog }
        #expect(settings.select(choice))
    }

    @Test("Profiles use distinct models. Signing out of the inactive plan never chooses a different default.")
    func plans() async throws {
        let fixture = try ChatGPTFixture()
        let assistant = AssistantSettings(
            defaults: defaults, keys: keys, http: ProviderTestHTTP { try fixture.respond($0) })
        let settings = ProviderSettings(assistant: assistant, cleanup: CleanupSettings(defaults: defaults, keys: keys))
        guard AssistantSettings.Cloud.available.contains(.chatGPT) else {
            #expect(!settings.all.contains(.chatGPT(nil)))
            #expect(!settings.select(ModelSelection(connection: .chatGPT(UUID()), modelID: "one")))
            return
        }
        let accounts = assistant.providers.chatGPT
        let a = try await accounts.complete(fixture.attempt, callback: fixture.callback, returning: nil)
        let b = try await accounts.complete(fixture.attempt, callback: fixture.callback, returning: nil)
        #expect(a.id != b.id && assistant.selection == nil)
        let first = ModelSelection(connection: .chatGPT(a.id), modelID: "one")
        let second = ModelSelection(connection: .chatGPT(b.id), modelID: "two")
        try await settings.load(first.connection) { [.init(id: "one", name: "One")] }
        try await settings.load(second.connection) { [.init(id: "two", name: "Two")] }
        #expect(settings.select(first))
        #expect(settings.select(second))
        #expect(assistant.model(for: first.connection) == "one")
        let revision = assistant.selectionRevision
        _ = try await accounts.signOut(a.id)
        #expect(!settings.select(first))
        #expect(assistant.selection == second && assistant.selectionRevision == revision)
        #expect(AssistantSettings(defaults: defaults, keys: keys).selection == second)
        _ = try await accounts.signOut(b.id)
        #expect(!assistant.isOn && assistant.selectedItem == nil)
        #expect(settings.problem(.chatGPT(b.id)) == "Sign in again")
        #expect(AssistantSettings(defaults: defaults, keys: keys).selectedItem == nil)
        _ = try await accounts.complete(fixture.attempt, callback: fixture.callback, returning: b.id)
        #expect(assistant.accountIssue == nil && !assistant.isOn)
        #expect(settings.status(.chatGPT(b.id)) == "Signed in")
        #expect(settings.select(second) && assistant.isOn)
        await #expect(throws: ChatGPTError.usageLimit) {
            try await accounts.withAccess(to: b.id) { _ -> Void in throw ChatGPTError.usageLimit }
        }
        let renewed = try await accounts.complete(fixture.attempt, callback: fixture.callback, returning: b.id)
        #expect(renewed.status == .limited && !assistant.isOn)
        try await accounts.resume(b.id)
        #expect(assistant.selection == second && assistant.isOn)
    }
}

extension ProviderSettingsTests {
    @Test("Quick switching needs two configured assistants and rechecks activity, credentials and revision")
    func quickSwitch() throws {
        let assistant = AssistantSettings(defaults: defaults, keys: keys)
        let cleanup = CleanupSettings(defaults: defaults, keys: keys)
        let settings = ProviderSettings(assistant: assistant, cleanup: cleanup)
        let first = ModelSelection(connection: .openAI, modelID: "manual")
        let other = ModelSelection(connection: .anthropic, modelID: AssistantSettings.Cloud.anthropic.suggestedModel)
        try settings.saveKey("one", for: .api(.openAI))
        try settings.saveKey("voice", for: .fish)
        #expect(settings.quickItems.isEmpty)
        #expect(settings.select(first))
        #expect(settings.quickItems.isEmpty)
        try settings.saveKey("two", for: .api(.anthropic))
        #expect(Set(settings.quickItems) == [.api(.openAI), .api(.anthropic)])
        let revision = assistant.selectionRevision
        #expect(!settings.quickSwitch(other, revision: revision, busy: true))
        #expect(assistant.selection == first)
        #expect(settings.quickSwitch(other, revision: revision, busy: false))
        #expect(!settings.quickSwitch(first, revision: revision, busy: false))
        #expect(assistant.selection == other && !cleanup.enabled && assistant.voice == .mac)
        try settings.saveKey(nil, for: .api(.openAI))
        #expect(settings.quickItems.isEmpty)
        #expect(!settings.quickSwitch(first, revision: assistant.selectionRevision, busy: false))
        try settings.saveKey("one", for: .api(.openAI))
        assistant.brain = .off
        #expect(settings.quickItems.isEmpty)
        #expect(!settings.quickSwitch(first, revision: assistant.selectionRevision, busy: false))
    }
}

extension ProviderSettingsTests {
    @Test("Draft server discovery never changes the working server’s status")
    func serverDraft() async throws {
        let assistant = AssistantSettings(defaults: defaults, keys: keys)
        let settings = ProviderSettings(assistant: assistant, cleanup: CleanupSettings(defaults: defaults, keys: keys))
        let original = try #require(settings.connection(.local))
        let selection = ModelSelection(connection: original, modelID: "first")
        #expect(settings.select(selection))
        let draft = try #require(ProviderSettings.local("http://localhost:11434/v1"))
        await #expect(throws: AssistantError.offline) {
            try await settings.load(draft) { throw AssistantError.offline }
        }
        #expect(settings.problem(.local) == nil)
        #expect(assistant.selection == selection)
        try await settings.load(.claudeCode) { [.init(id: "sonnet", name: "Sonnet")] }
        #expect(settings.quickItems.contains(.claudeCode))
        var emitted: [ModelSelection?] = []
        assistant.onSelectionChange = { _ in emitted.append(assistant.selection) }
        let cloud = ModelSelection(connection: .claudeCode, modelID: "sonnet")
        #expect(settings.quickSwitch(cloud, revision: assistant.selectionRevision, busy: false))
        #expect(settings.select(selection))
        #expect(emitted == [cloud, selection])
        assistant.onSelectionChange = nil
    }

    @Test("An invalid custom cleanup server is visible on its default")
    func invalidServer() {
        let assistant = AssistantSettings(defaults: defaults, keys: keys)
        let cleanup = CleanupSettings(defaults: defaults, keys: keys)
        let settings = ProviderSettings(assistant: assistant, cleanup: cleanup)
        cleanup.provider = .other
        cleanup.enabled = true
        cleanup.address = ""
        #expect(settings.problem(.api(.other)) == "Server unavailable")
        #expect(!settings.canUse(.other))
    }

    @Test("A replacement invalidates a queued cleanup even after switching away and back")
    func replacement() throws {
        let assistant = AssistantSettings(defaults: defaults, keys: keys)
        let cleanup = CleanupSettings(defaults: defaults, keys: keys)
        let settings = ProviderSettings(assistant: assistant, cleanup: cleanup)
        try settings.saveKey("first", for: .api(.openAI))
        #expect(settings.selectCleanup(.openAI, model: "editor", address: cleanup.address(for: .openAI)))
        let revision = cleanup.credentialRevision
        try settings.saveKey("unrelated", for: .api(.anthropic))
        #expect(cleanup.credentialRevision == revision)
        cleanup.provider = .anthropic
        try settings.saveKey("next", for: .api(.openAI))
        cleanup.provider = .openAI
        #expect(cleanup.credentialRevision != revision)
        #expect(cleanup.model == "editor" && cleanup.hasKey)
    }
}
