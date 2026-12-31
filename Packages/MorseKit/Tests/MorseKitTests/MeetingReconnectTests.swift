import Foundation
import Testing

@testable import MorseChatGPT
@testable import MorseMeetings
@testable import MorseModels
@testable import MorseShell

/// Disconnected behind Morse's back, then connected again: a new decision, even if the launch check couldn't see it.
extension MeetingWriterChoiceTests {
    /// Reopens with the Keychain locked, as at a launch before the user unlocks it, then unlocks it.
    func reopenLocked(_ respond: @escaping @Sendable (URLRequest) throws -> (Int, String)) -> ProviderSettings {
        fixture.keys.trouble.withLock { $0 = .locked }
        defer { fixture.keys.trouble.withLock { $0 = .none } }
        let settings = fixture.reopen(http: ProviderTestHTTP(respond: respond))
        #expect(settings.summary.grant != nil, "a locked Keychain says nothing")
        return settings
    }

    @Test func signingBackInAfterALockedLaunchDoesntReviveThePermission() async throws {
        defer { try? FileManager.default.removeItem(at: library.root) }
        let sent = SummaryRequestTests.Sent(), auth = try ChatGPTFixture()
        let respond: @Sendable (URLRequest) throws -> (Int, String) = {
            if $0.url?.path().contains("revoke") == true { return (200, "{}") }
            if $0.url?.host == "auth.openai.com" { return try auth.respond($0) }
            sent.add($0)
            return (200, Self.planPage)
        }
        let before = fixture.reopen(http: ProviderTestHTTP(respond: respond))
        let id = try await SummaryChoiceTests.plan(in: before, auth)
        try #require(before.selectSummary(.plan(id, "gpt-6.1-terra")))
        _ = try await ChatGPTAccounts(keys: fixture.keys, http: ProviderTestHTTP(respond: respond)).signOut(id)

        let settings = reopenLocked(respond)
        let notes = app(settings)
        let meeting = try recorded(notes)
        // The browser never opens here, so the callback comes from the test.
        await #expect(throws: (any Error).self) { try await settings.signIn(returning: id, open: { _ in false }) }
        _ = try await settings.accounts.providers.chatGPT.complete(
            auth.attempt, callback: auth.callback, returning: id)
        #expect(settings.profile(.chatGPT(id))?.status == .ready)
        notes.all = library.all()
        await notes.writeUp(meeting)
        #expect(notes.all.first?.transcript.isEmpty == false)
        #expect(sent.all.isEmpty)
        #expect(settings.summaryModel == .onThisMac)
    }

    @Test func savingAKeyAfterALockedLaunchDoesntReviveThePermission() async throws {
        defer { try? FileManager.default.removeItem(at: library.root) }
        let sent = SummaryRequestTests.Sent()
        let before = try openAI(sent)
        try #require(before.selectSummary(SummaryChoiceTests.terra(before)))
        for account in fixture.keys.accounts { try fixture.keys.setKey(nil, for: account) }

        let settings = reopenLocked {
            sent.add($0)
            return (200, Self.page)
        }
        let notes = app(settings)
        let meeting = try recorded(notes)
        try settings.saveKey("again", for: .api(.openAI))
        notes.all = library.all()
        await notes.writeUp(meeting)
        #expect(notes.all.first?.transcript.isEmpty == false)
        #expect(sent.all.isEmpty)
        #expect(settings.summaryModel == .onThisMac)
    }

    @Test func reconnectingKeepsThePermissionUnlessTheAccountIsGone() async throws {
        let auth = try ChatGPTFixture()
        let settings = fixture.reopen(http: ProviderTestHTTP { try auth.respond($0) })
        try settings.saveKey("one", for: .api(.openAI))
        try #require(settings.selectSummary(SummaryChoiceTests.terra(settings)))
        let key = try #require(settings.summary.grant)
        try settings.saveKey("two", for: .api(.openAI))
        #expect(settings.summary.grant == key, "a key replaced")

        let id = try await SummaryChoiceTests.plan(in: settings, auth)
        try #require(settings.selectSummary(.plan(id, "gpt-6.1-terra")))
        let plan = try #require(settings.summary.grant)
        await #expect(throws: ChatGPTError.usageLimit) {
            try await settings.accounts.providers.chatGPT.withAccess(to: id) { _ in throw ChatGPTError.usageLimit }
        }
        for trouble in [ProviderTestKeys.Trouble.none, .wontGive, .locked] {
            fixture.keys.trouble.withLock { $0 = trouble }
            _ = try? await settings.signIn(returning: id, open: { _ in false })
            try settings.saveKey("other", for: .api(.groq))
            #expect(settings.summary.grant == plan)
        }
    }
}
