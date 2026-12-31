import Foundation
import Testing

@testable import MorseChatGPT
@testable import MorseModels
@testable import MorseShell

/// When the permission to send meetings ends, however Morse or the account went away.
@Suite @MainActor struct SummaryPermissionTests {
    let fixture = ProviderFixture()
    var keys: ProviderTestKeys { fixture.keys }

    /// Preferences that stop saving after a few changes, like a Mac that loses power.
    final class Interrupted: UserDefaults {
        var left = Int.max
        private func saves() -> Bool {
            left -= 1
            return left >= 0
        }
        override func set(_ value: Any?, forKey key: String) { if saves() { super.set(value, forKey: key) } }
        override func removeObject(forKey key: String) { if saves() { super.removeObject(forKey: key) } }
    }

    @Test("A switch cut off part-way never pairs one account with another's permission", arguments: 0..<5)
    func interrupted(_ saved: Int) throws {
        let domain = "morse-interrupted-\(UUID())"
        let defaults = try #require(Interrupted(suiteName: domain))
        defer { defaults.removePersistentDomain(forName: domain) }
        let settings = ProviderSettings(defaults: defaults, keys: keys)
        try settings.saveKey("one", for: .api(.openAI))
        try settings.saveKey("two", for: .api(.anthropic))
        let first = SummaryChoiceTests.terra(settings)
        try #require(settings.selectSummary(first))
        let grant = try #require(settings.summary.grant)
        defaults.left = saved
        settings.selectSummary(
            .api(.anthropic, "claude-sonnet-5-6", address: settings.cleanup.address(for: .anthropic)))
        let reopened = ProviderSettings(defaults: defaults, keys: keys)
        #expect((reopened.summaryModel == first) == (reopened.summary.grant == grant))
        #expect((reopened.summaryModel == .onThisMac) == (reopened.summary.grant == nil))
    }

    /// Connected with a plan, and meetings going to it.
    func onPlan() async throws -> (ProviderSettings, UUID, ChatGPTFixture) {
        let auth = try ChatGPTFixture()
        let settings = fixture.reopen(
            http: ProviderTestHTTP {
                $0.url?.path().contains("revoke") == true ? (200, "{}") : try auth.respond($0)
            })
        let id = try await SummaryChoiceTests.plan(in: settings, auth)
        try #require(settings.selectSummary(.plan(id, "gpt-6.1-terra")))
        return (settings, id, auth)
    }

    @Test("Signed out in the Keychain only: the choice is cleared at launch, and signing in doesn't revive it")
    func signedOutElsewhere() async throws {
        let (_, id, auth) = try await onPlan()
        // Another copy of Morse, or this one quitting before it could say so.
        let other = ChatGPTAccounts(keys: keys, http: ProviderTestHTTP { _ in (200, "{}") })
        _ = try await other.signOut(id)
        let relaunched = fixture.reopen(http: ProviderTestHTTP { try auth.respond($0) })
        #expect(relaunched.summaryModel == .onThisMac)
        _ = try await relaunched.accounts.providers.chatGPT.complete(
            auth.attempt, callback: auth.callback, returning: id)
        #expect(relaunched.profile(.chatGPT(id))?.status == .ready)
        #expect(relaunched.summary.grant == nil && fixture.reopen().summary.grant == nil)
    }

    @Test("A key gone from the Keychain clears the choice at launch, and a new one doesn't revive it")
    func keyGoneElsewhere() throws {
        let settings = fixture.providers
        try settings.saveKey("key", for: .api(.openAI))
        try #require(settings.selectSummary(SummaryChoiceTests.terra(settings)))
        for account in keys.accounts { try keys.setKey(nil, for: account) }
        let relaunched = fixture.reopen()
        try relaunched.saveKey("again", for: .api(.openAI))
        #expect(relaunched.summaryModel == .onThisMac && relaunched.summary.grant == nil)
        // A server that needs none has none to lose.
        let here = relaunched.cleanup.address(for: .ollama)
        try #require(relaunched.selectSummary(.api(.ollama, "qwen", address: here)))
        #expect(fixture.reopen().summary.grant != nil)
    }

    @Test(
        "A Keychain that can't be read doesn't end the permission",
        arguments: [ProviderTestKeys.Trouble.wontGive, .locked])
    func unreadable(_ trouble: ProviderTestKeys.Trouble) async throws {
        let (settings, _, _) = try await onPlan()
        let plan = settings.summary.grant
        keys.trouble.withLock { $0 = trouble }
        #expect(fixture.reopen().summary.grant == plan)
        keys.trouble.withLock { $0 = .none }
        try settings.saveKey("key", for: .api(.openAI))
        try #require(settings.selectSummary(SummaryChoiceTests.terra(settings)))
        let key = settings.summary.grant
        keys.trouble.withLock { $0 = trouble }
        #expect(key != nil && fixture.reopen().summary.grant == key)
    }

    @Test("A plan at its limit keeps the permission")
    func lapsed() async throws {
        let (settings, id, _) = try await onPlan()
        let chatGPT = settings.accounts.providers.chatGPT
        await #expect(throws: ChatGPTError.usageLimit) {
            try await chatGPT.withAccess(to: id) { _ in throw ChatGPTError.usageLimit }
        }
        let relaunched = fixture.reopen()
        #expect(relaunched.profile(.chatGPT(id))?.status == .limited)
        #expect(relaunched.summary.grant != nil && relaunched.summary.grant == settings.summary.grant)
    }

    @Test("Signing out ends the permission before the Keychain changes")
    func signingOut() async throws {
        let (settings, id, _) = try await onPlan()
        keys.trouble.withLock { $0 = .readOnly }
        await #expect(throws: (any Error).self) { try await settings.signOut(id) }
        let relaunched = fixture.reopen()
        #expect(relaunched.profile(.chatGPT(id))?.status == .ready, "still signed in")
        #expect(relaunched.summaryModel == .onThisMac && relaunched.summary.grant == nil)
    }

    @Test("Removing a key ends the permission before the Keychain changes")
    func removingAKey() throws {
        let settings = fixture.providers
        try settings.saveKey("key", for: .api(.openAI))
        try #require(settings.selectSummary(SummaryChoiceTests.terra(settings)))
        keys.trouble.withLock { $0 = .readOnly }
        #expect(throws: (any Error).self) { try settings.saveKey(nil, for: .api(.openAI)) }
        let relaunched = fixture.reopen()
        #expect(relaunched.hasKey(.api(.openAI)))
        #expect(relaunched.summaryModel == .onThisMac && relaunched.summary.grant == nil)
    }
}
