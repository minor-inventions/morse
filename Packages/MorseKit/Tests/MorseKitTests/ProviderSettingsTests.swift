import Foundation
import Testing

@testable import MorseChatGPT
@testable import MorseDictation
@testable import MorseModels

@MainActor
@Suite struct ProviderSettingsTests {
    private let test = ProviderFixture()

    @Test("Saving a key on the suggested port configures only that preset and leaves cleanup off")
    func setupOneServer() throws {
        let fixture = ProviderFixture()
        try fixture.providers.saveKey("fixture", for: .api(.ollama))
        let next = fixture.reopen()
        #expect(next.configured == [.api(.ollama)])
        #expect(!next.cleanup.enabled)
    }

    @Test("A loopback port or an optional key on one server does not configure a second server")
    func optionalServers() throws {
        let fixture = ProviderFixture()
        let settings = fixture.providers
        let address = settings.cleanup.address(for: .ollama)
        try #require(settings.selectCleanup(.ollama, model: "local", address: address))
        #expect(settings.configured == [.api(.ollama)])
        #expect(settings.usedFor(.api(.lmStudio)).isEmpty)
        try settings.saveKey("test", for: .api(.ollama))
        #expect(settings.configured == [.api(.ollama)])
        #expect(settings.usedFor(.api(.lmStudio)).isEmpty)
        #expect(fixture.reopen().configured == [.api(.ollama)])
    }

    @Test("Adding and browsing change nothing. A switch publishes one complete destination.")
    func independentChoices() throws {
        let settings = test.reopen(
            http: ProviderTestHTTP { _ in
                Issue.record("Browsing contacted a provider")
                throw URLError(.badURL)
            })
        let assistant = settings.assistant
        let cleanup = settings.cleanup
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
        let restored = test.reopen().assistant
        #expect(restored.selection == first)
        #expect(restored.model(for: .anthropic) == second.modelID)
        #expect(!cleanup.enabled && cleanup.provider == nil)
    }
}

extension ProviderSettingsTests {
    @Test("Rejection, repair and removal are scoped to the shared account")
    func sharedItem() async throws {
        let settings = test.reopen(
            http: ProviderTestHTTP { request in
                #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer old")
                return (401, "{}")
            })
        let assistant = settings.assistant
        let cleanup = settings.cleanup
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
        #expect(settings.problem(api) == nil && settings.hasKey(api))
        #expect((try assistant.makePlanner() as? ResponsesPlanner)?.key == "new")
        #expect((cleanup.makeCleanup() as? OpenAICompatibleCleanup)?.key == "new")
        try settings.saveKey(nil, for: api)
        #expect(!settings.hasKey(api))
        #expect(throws: AssistantError.self) { try assistant.makePlanner() }
        #expect((cleanup.makeCleanup() as? Unavailable)?.reason == .noKey)
        #expect(!settings.select(choice))
        #expect(assistant.selection == choice && cleanup.provider == .openAI)
        #expect(settings.hasKey(.api(.anthropic)))
    }

    @Test("An unavailable catalog leaves a working model and account alone")
    func offline() async throws {
        let settings = test.reopen(
            http: ProviderTestHTTP { _ in
                throw URLError(.notConnectedToInternet)
            })
        let assistant = settings.assistant
        try settings.saveKey("one", for: .api(.openAI))
        let choice = ModelSelection(connection: .openAI, modelID: "custom")
        #expect(settings.select(choice))
        let revision = assistant.selectionRevision
        await #expect(throws: AssistantError.self) { try await settings.load(.openAI) }
        #expect(settings.canUse(choice))
        #expect(assistant.selectionRevision == revision)
        #expect(assistant.selection == choice && settings.hasKey(.api(.openAI)))
    }

    @Test("A custom address cannot borrow the previous server’s key or change an open choice")
    func serverIsolation() throws {
        let settings = test.providers
        let assistant = settings.assistant
        let cleanup = settings.cleanup
        let original = "https://example.org/v1"
        cleanup.setAddress(original, for: .other)
        try settings.saveKey("first", for: .api(.other))
        cleanup.setAddress("https://example.com/v1", for: .other)
        #expect(!settings.canUse(.other))
        try settings.saveKey("second", for: .api(.other))
        #expect(!settings.selectCleanup(.other, model: "model", address: original))
        #expect(!cleanup.enabled && assistant.selection == nil)
    }
}

extension ProviderSettingsTests {
    @Test("Profiles use distinct models. Signing out of the inactive plan never chooses a different default.")
    func plans() async throws {
        let fixture = try ChatGPTFixture()
        let settings = test.reopen(http: ProviderTestHTTP { try fixture.respond($0) })
        let assistant = settings.assistant
        try settings.saveKey("paid-key", for: .api(.openAI))
        assistant.cloudModel = "paid"
        let accounts = assistant.providers.chatGPT
        let a = try await accounts.complete(fixture.attempt, callback: fixture.callback, returning: nil)
        let b = try await accounts.complete(fixture.attempt, callback: fixture.callback, returning: nil)
        #expect(a.id != b.id && assistant.selection == nil)
        for profile in [a, b] {
            #expect(profile.label == "person@example.com · " + profile.id.uuidString.prefix(6))
        }
        #expect(assistant.chatGPTIDs == [a.id, b.id])
        let first = ModelSelection(connection: .chatGPT(a.id), modelID: "one")
        let second = ModelSelection(connection: .chatGPT(b.id), modelID: "two")
        try await settings.load(first.connection) { [.init(id: "one", name: "One")] }
        try await settings.load(second.connection) { [.init(id: "two", name: "Two")] }
        #expect(settings.select(first))
        #expect(settings.select(second))
        #expect(assistant.model(for: first.connection) == "one")
        let restored = test.reopen()
        #expect(restored.assistant.selection == second)
        #expect(restored.assistant.model(for: .openAI) == "paid")
        #expect(restored.assistant.chatGPTIDs == [a.id, b.id])
        #expect(restored.assistant.chatGPTHostID == assistant.chatGPTHostID)
        #expect(restored.select(first) && restored.assistant.selection == first)
        #expect(restored.select(second))
        #expect(!test.defaults.dictionaryRepresentation().values.contains { "\($0)".contains("paid-key") })
        let revision = assistant.selectionRevision
        _ = try await accounts.signOut(a.id)
        #expect(!settings.select(first))
        #expect(assistant.selection == second && assistant.selectionRevision == revision)
        #expect(test.reopen().assistant.selection == second)
        _ = try await accounts.signOut(b.id)
        #expect(!settings.select(second))  // The cached menu item must not reactivate the plan.
        #expect(!assistant.isOn && assistant.selectedItem == nil && assistant.chatGPTAccount?.status == .signedOut)
        #expect(throws: AssistantError.self) { try assistant.makePlanner() }
        #expect(settings.problem(.chatGPT(b.id)) == "Sign in again")
        #expect(test.reopen().assistant.selectedItem == nil)
        _ = try await accounts.complete(fixture.attempt, callback: fixture.callback, returning: b.id)
        #expect(assistant.chatGPTAccount?.status != .signedOut && !assistant.isOn)
        #expect(settings.status(.chatGPT(b.id)) == "Signed in")
        #expect(settings.select(second) && assistant.isOn)
        await #expect(throws: ChatGPTError.usageLimit) {
            try await accounts.withAccess(to: b.id) { _ -> Void in throw ChatGPTError.usageLimit }
        }
        let renewed = try await accounts.complete(fixture.attempt, callback: fixture.callback, returning: b.id)
        #expect(renewed.status == .limited && !assistant.isOn)
        try await accounts.resume(b.id)
        #expect(assistant.selection == second && assistant.isOn)
        #expect(settings.select(ModelSelection(connection: .openAI, modelID: "paid")))
        #expect((try assistant.makePlanner() as? ResponsesPlanner)?.key == "paid-key")
    }
}

extension ProviderSettingsTests {
    @Test("Quick switching needs two configured assistants and rechecks activity, credentials and revision")
    func quickSwitch() throws {
        let settings = test.providers
        let assistant = settings.assistant
        let cleanup = settings.cleanup
        let first = ModelSelection(connection: .openAI, modelID: "manual")
        let other = ModelSelection(connection: .anthropic, modelID: AssistantSettings.Cloud.anthropic.suggestedModel)
        try settings.saveKey("one", for: .api(.openAI))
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
        #expect(assistant.selection == other && !cleanup.enabled)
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
    @Test("An invalid custom cleanup server is visible on its default")
    func invalidServer() {
        let settings = test.providers
        let cleanup = settings.cleanup
        cleanup.provider = .other
        cleanup.enabled = true
        cleanup.address = ""
        #expect(settings.problem(.api(.other)) == "Server unavailable")
        #expect(!settings.canUse(.other))
    }

    @Test("A replacement invalidates a queued cleanup even after switching away and back")
    func replacement() throws {
        let settings = test.providers
        let cleanup = settings.cleanup
        try settings.saveKey("first", for: .api(.openAI))
        #expect(settings.selectCleanup(.openAI, model: "editor", address: cleanup.address(for: .openAI)))
        let revision = cleanup.credentialRevision
        try settings.saveKey("unrelated", for: .api(.anthropic))
        #expect(cleanup.credentialRevision == revision)
        cleanup.provider = .anthropic
        try settings.saveKey("next", for: .api(.openAI))
        cleanup.provider = .openAI
        #expect(cleanup.credentialRevision != revision)
        #expect(cleanup.model == "editor" && settings.hasKey(.api(.openAI)))
    }
}

extension ProviderSettingsTests {
    /// Morse Dev copies the release's preferences on its first start but has its own Keychain, and a
    /// user can delete an item in Keychain Access: neither leaves a sign-in to renew.
    @Test("An account whose Keychain item is gone isn't listed or offered to sign in again, and comes back with it")
    func missingSignIn() async throws {
        let fixture = try ChatGPTFixture()
        let settings = test.reopen(http: ProviderTestHTTP { try fixture.respond($0) })
        let accounts = settings.assistant.providers.chatGPT
        let a = try await accounts.complete(fixture.attempt, callback: fixture.callback, returning: nil)
        let b = try await accounts.complete(fixture.attempt, callback: fixture.callback, returning: nil)
        let item = try #require(test.keys.key(for: ChatGPTAccounts.account(b.id)))
        try test.keys.setKey(nil, for: ChatGPTAccounts.account(b.id))
        #expect(settings.assistant.chatGPTIDs == [a.id])
        #expect(settings.problem(.chatGPT(b.id)) == "Choose a model")
        let restored = test.reopen()
        #expect(restored.assistant.chatGPTIDs == [a.id])
        #expect(restored.all.filter { $0.cloud == .chatGPT } == [.chatGPT(a.id), .chatGPT(nil)])
        try test.keys.setKey(item, for: ChatGPTAccounts.account(b.id))
        #expect(settings.assistant.chatGPTIDs == [a.id, b.id])
        #expect(test.reopen().assistant.chatGPTIDs == [a.id, b.id])
    }
}
