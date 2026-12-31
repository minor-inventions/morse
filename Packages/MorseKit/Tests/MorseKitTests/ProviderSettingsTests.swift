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

    @Test("Adding accounts and browsing change nothing")
    func independentChoices() throws {
        let settings = test.reopen(
            http: ProviderTestHTTP { _ in
                Issue.record("Browsing contacted a provider")
                throw URLError(.badURL)
            })
        let cleanup = settings.cleanup
        try settings.saveKey("one", for: .api(.openAI))
        try settings.saveKey("two", for: .api(.gemini))
        #expect(settings.configured.count == 2)
        #expect(!cleanup.enabled && cleanup.provider == nil)
        #expect(settings.selectCleanup(.openAI, model: "manual", address: cleanup.address(for: .openAI)))
        #expect(settings.selectCleanup(.gemini, model: "other", address: cleanup.address(for: .gemini)))
        let restored = test.reopen().cleanup
        #expect(restored.enabled && restored.provider == .gemini && restored.model == "other")
        #expect(restored.model(for: .openAI) == "manual")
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
        let cleanup = settings.cleanup
        let api = ProviderItem.api(.openAI)
        try settings.saveKey("old", for: api)
        try settings.saveKey("keep", for: .api(.anthropic))
        #expect(settings.selectCleanup(.openAI, model: "cleanup", address: cleanup.address(for: .openAI)))
        #expect(settings.usedFor(api) == ["Cleanup"])
        await #expect(throws: AssistantError.badKey) { try await settings.load(.openAI) }
        #expect(settings.problem(api) == "Key rejected")
        #expect(!settings.canUse(.openAI))
        try settings.saveKey("new", for: api)
        #expect(settings.problem(api) == nil && settings.hasKey(api))
        #expect((cleanup.makeCleanup() as? OpenAICompatibleCleanup)?.key == "new")
        try settings.saveKey(nil, for: api)
        #expect(!settings.hasKey(api))
        #expect((cleanup.makeCleanup() as? Unavailable)?.reason == .noKey)
        #expect(cleanup.provider == .openAI && cleanup.model == "cleanup")
        #expect(settings.hasKey(.api(.anthropic)))
    }

    @Test("An unavailable catalog leaves a working model and account alone")
    func offline() async throws {
        let settings = test.reopen(
            http: ProviderTestHTTP { _ in
                throw URLError(.notConnectedToInternet)
            })
        let cleanup = settings.cleanup
        try settings.saveKey("one", for: .api(.openAI))
        #expect(settings.selectCleanup(.openAI, model: "custom", address: cleanup.address(for: .openAI)))
        await #expect(throws: AssistantError.self) { try await settings.load(.openAI) }
        #expect(settings.canUse(.openAI) && settings.hasKey(.api(.openAI)))
        #expect(cleanup.enabled && cleanup.model == "custom")
    }

    @Test("A custom address cannot borrow the previous server’s key or change an open choice")
    func serverIsolation() throws {
        let settings = test.providers
        let cleanup = settings.cleanup
        let original = "https://example.org/v1"
        cleanup.setAddress(original, for: .other)
        try settings.saveKey("first", for: .api(.other))
        cleanup.setAddress("https://example.com/v1", for: .other)
        #expect(!settings.canUse(.other))
        try settings.saveKey("second", for: .api(.other))
        #expect(!settings.selectCleanup(.other, model: "model", address: original))
        #expect(!cleanup.enabled)
    }
}

extension ProviderSettingsTests {
    @Test("Each plan keeps its own models, and signing out of one never moves cleanup to the other or to a key")
    func plans() async throws {
        let fixture = try ChatGPTFixture()
        let settings = test.reopen(http: ProviderTestHTTP { try fixture.respond($0) })
        let cleanup = settings.cleanup
        try settings.saveKey("paid-key", for: .api(.openAI))
        let accounts = settings.accounts.providers.chatGPT
        let a = try await accounts.complete(fixture.attempt, callback: fixture.callback, returning: nil)
        let b = try await accounts.complete(fixture.attempt, callback: fixture.callback, returning: nil)
        #expect(a.id != b.id && !cleanup.enabled)
        for profile in [a, b] {
            #expect(profile.label == "person@example.com · " + profile.id.uuidString.prefix(6))
        }
        #expect(settings.accounts.chatGPTIDs == [a.id, b.id])
        try await settings.load(.chatGPT(a.id)) { [.init(id: "one", name: "One")] }
        try await settings.load(.chatGPT(b.id)) { [.init(id: "two", name: "Two")] }
        #expect(settings.selectPlanCleanup(a.id, model: "one"))
        #expect(!settings.selectPlanCleanup(b.id, model: "one"))
        #expect(settings.selectPlanCleanup(b.id, model: "two"))
        let restored = test.reopen()
        #expect(restored.cleanup.source == .chatGPT(b.id) && restored.cleanup.model == "two")
        #expect(restored.accounts.chatGPTIDs == [a.id, b.id])
        #expect(restored.accounts.chatGPTHostID == settings.accounts.chatGPTHostID)
        #expect(!test.defaults.dictionaryRepresentation().values.contains { "\($0)".contains("paid-key") })
        _ = try await accounts.signOut(a.id)
        #expect(!settings.selectPlanCleanup(a.id, model: "one"))
        #expect(cleanup.enabled && cleanup.source == .chatGPT(b.id))
        #expect(test.reopen().cleanup.enabled)
        _ = try await accounts.signOut(b.id)
        #expect(!settings.selectPlanCleanup(b.id, model: "two"))  // A cached menu item can't bring it back.
        #expect(!cleanup.enabled && cleanup.forDictation == nil)
        #expect(settings.problem(.chatGPT(b.id)) == "Sign in again")
        _ = try await accounts.complete(fixture.attempt, callback: fixture.callback, returning: b.id)
        #expect(!cleanup.enabled)
        #expect(settings.status(.chatGPT(b.id)) == "Signed in")
        try await settings.load(.chatGPT(b.id)) { [.init(id: "two", name: "Two")] }
        #expect(settings.selectPlanCleanup(b.id, model: "two"))
        await #expect(throws: ChatGPTError.usageLimit) {
            try await accounts.withAccess(to: b.id) { _ -> Void in throw ChatGPTError.usageLimit }
        }
        let renewed = try await accounts.complete(fixture.attempt, callback: fixture.callback, returning: b.id)
        #expect(renewed.status == .limited && settings.problem(.chatGPT(b.id)) == "Plan limit reached")
        try await accounts.resume(b.id)
        #expect(settings.problem(.chatGPT(b.id)) == nil && cleanup.source == .chatGPT(b.id))
        #expect(settings.selectCleanup(.openAI, model: "paid", address: cleanup.address(for: .openAI)))
        #expect((cleanup.forDictation as? OpenAICompatibleCleanup)?.key == "paid-key")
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
        let accounts = settings.accounts.providers.chatGPT
        let a = try await accounts.complete(fixture.attempt, callback: fixture.callback, returning: nil)
        let b = try await accounts.complete(fixture.attempt, callback: fixture.callback, returning: nil)
        let item = try #require(test.keys.key(for: ChatGPTAccounts.account(b.id)))
        try test.keys.setKey(nil, for: ChatGPTAccounts.account(b.id))
        #expect(settings.accounts.chatGPTIDs == [a.id])
        #expect(settings.problem(.chatGPT(b.id)) == "Choose a model")
        let restored = test.reopen()
        #expect(restored.accounts.chatGPTIDs == [a.id])
        #expect(restored.all.filter { $0.isChatGPT } == [.chatGPT(a.id), .chatGPT(nil)])
        try test.keys.setKey(item, for: ChatGPTAccounts.account(b.id))
        #expect(settings.accounts.chatGPTIDs == [a.id, b.id])
        #expect(test.reopen().accounts.chatGPTIDs == [a.id, b.id])
    }
}
