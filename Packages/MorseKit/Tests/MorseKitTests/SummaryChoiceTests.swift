import Foundation
import Testing

@testable import MorseChatGPT
@testable import MorseModels
@testable import MorseShell
@testable import MorseSpeech

/// Who may write meeting summaries: on this Mac until the user says otherwise.
@Suite @MainActor struct SummaryChoiceTests {
    let fixture = ProviderFixture()

    static func terra(_ settings: ProviderSettings) -> SummaryModel {
        .api(.openAI, "gpt-6.1-terra", address: settings.cleanup.address(for: .openAI))
    }

    static func plan(in settings: ProviderSettings, _ auth: ChatGPTFixture, models: [String] = ["gpt-6.1-terra"])
        async throws -> UUID
    {
        let id = try await settings.accounts.providers.chatGPT.complete(
            auth.attempt, callback: auth.callback, returning: nil
        ).id
        try await settings.load(.chatGPT(id)) { models.map { .init(id: $0, name: $0) } }
        return id
    }

    @Test("Updating keeps summaries on this Mac, even with cloud cleanup already on")
    func updating() throws {
        let settings = fixture.providers
        try settings.saveKey("test", for: .api(.openAI))
        let address = settings.cleanup.address(for: .openAI)
        #expect(settings.selectCleanup(.openAI, model: "gpt-6-luna", address: address))
        let updated = fixture.reopen()
        #expect(updated.cleanup.enabled)
        #expect(updated.current(.summaries, speech: .standard) == .summary(.onThisMac))
        #expect(updated.usedFor(.api(.openAI)) == ["Cleanup"])
    }

    @Test("Connecting an account or loading its models never picks one")
    func connecting() async throws {
        let auth = try ChatGPTFixture()
        let settings = fixture.reopen(http: ProviderTestHTTP { try auth.respond($0) })
        let id = try await Self.plan(in: settings, auth)
        #expect(settings.recommended(from: .chatGPT(id)).contains(.summary(.plan(id, "gpt-6.1-terra"))))
        #expect(settings.summaryModel == .onThisMac)
        #expect(!settings.cleanup.enabled)
    }

    @Test("The choice is saved apart from cleanup's")
    func separate() throws {
        let settings = fixture.providers
        try settings.saveKey("test", for: .api(.openAI))
        let terra = Self.terra(settings)
        #expect(settings.isValid(.summary(terra)))
        #expect(settings.selectSummary(terra))
        #expect(!settings.cleanup.enabled)
        let reopened = fixture.reopen()
        #expect(reopened.summaryModel == terra)
        #expect(reopened.label(.summary(terra)) == "GPT-6.1 Terra")
        #expect(reopened.usedFor(.api(.openAI)) == ["Meeting summaries"])
        #expect(reopened.selectSummary(.onThisMac))
        #expect(fixture.reopen().summaryModel == .onThisMac)
    }

    @Test("One recommendation each for the plan, OpenAI and Anthropic, only from a list that has it")
    func recommendations() async throws {
        let settings = fixture.providers
        for provider in [CleanupProvider.openAI, .anthropic, .gemini, .groq] {
            try settings.saveKey("test", for: .api(provider))
        }
        func summaries(_ provider: CleanupProvider) -> [String] {
            settings.recommended(from: .api(provider)).filter { $0.task == .summaries }.map(\.id)
        }
        #expect(summaries(.openAI).isEmpty, "not before its list says the account has it")
        try await settings.load(.openAI) {
            [.init(id: "gpt-6-luna", name: "L"), .init(id: "gpt-6.1-terra", name: "T")]
        }
        try await settings.load(.anthropic) { [.init(id: "claude-sonnet-5-6", name: "Claude Sonnet 5.6")] }
        #expect(summaries(.openAI) == ["gpt-6.1-terra"])
        #expect(summaries(.anthropic) == ["claude-sonnet-5-6"])
        #expect(summaries(.gemini).isEmpty && summaries(.groq).isEmpty)
        #expect(!settings.options(.api(.gemini), for: .summaries).isEmpty, "untested, but the user can pick it")
        try await settings.load(.anthropic) { [.init(id: "claude-haiku-5-5", name: "Haiku")] }
        #expect(summaries(.anthropic).isEmpty)
        #expect(settings.options(.api(.anthropic), for: .summaries).isEmpty)
    }

    @Test("Claude Code is never offered for summaries")
    func claudeCode() {
        #expect(!ProviderItem.claudeCLI.supports(.summaries))
        #expect(fixture.providers.options(.claudeCLI, for: .summaries).isEmpty)
    }

    @Test("Removing the key goes back to this Mac, and saving one again doesn't resume")
    func removedKey() throws {
        let settings = fixture.providers
        try settings.saveKey("test", for: .api(.openAI))
        try #require(settings.selectSummary(Self.terra(settings)))
        try settings.saveKey("new", for: .api(.openAI))
        #expect(settings.summaryModel == Self.terra(settings), "a new key for the same provider keeps the choice")
        try settings.saveKey(nil, for: .api(.openAI))
        #expect(settings.summaryModel == .onThisMac)
        try settings.saveKey("again", for: .api(.openAI))
        #expect(fixture.reopen().summaryModel == .onThisMac)
    }

    @Test("Signing out of ChatGPT goes back to this Mac")
    func signedOut() async throws {
        let auth = try ChatGPTFixture()
        let settings = fixture.reopen(
            http: ProviderTestHTTP {
                $0.url?.path().contains("revoke") == true ? (200, "{}") : try auth.respond($0)
            })
        let id = try await Self.plan(in: settings, auth)
        try #require(settings.selectSummary(.plan(id, "gpt-6.1-terra")))
        #expect(!settings.selectSummary(.plan(id, "not-listed")))
        _ = try await settings.accounts.providers.chatGPT.signOut(id)
        #expect(settings.summaryModel == .onThisMac)
        #expect(fixture.reopen().summaryModel == .onThisMac)
    }

    @Test("After a relaunch the picked plan model works before its list loads. A list without it says so.")
    func relaunched() async throws {
        let auth = try ChatGPTFixture()
        let settings = fixture.reopen(http: ProviderTestHTTP { try auth.respond($0) })
        let id = try await Self.plan(in: settings, auth, models: ["other", "gpt-6.1-terra"])
        #expect(settings.summaryOptions(.chatGPT(id)).map(\.id) == ["gpt-6.1-terra", "other"])
        let terra = SummaryModel.plan(id, "gpt-6.1-terra")
        try #require(settings.selectSummary(terra))
        let reopened = fixture.reopen()
        #expect(reopened.summaryOptions(.chatGPT(id)) == [terra])
        #expect(reopened.problem(for: .summaries) == nil)
        try await reopened.load(.chatGPT(id)) { [.init(id: "other", name: "Other")] }
        #expect(reopened.problem(for: .summaries) == "Choose a model")
        #expect(reopened.summaryModel == terra)
    }

    @Test("Moving a server ends the permission for good, even if it moves back")
    func movedServer() throws {
        let settings = fixture.providers
        let here = settings.cleanup.address(for: .ollama)
        let model = SummaryModel.api(.ollama, "qwen", address: here)
        try #require(settings.selectSummary(model))
        let grant = try #require(settings.summary.grant)
        settings.cleanup.setAddress("https://example.org/v1", for: .ollama)
        #expect(settings.summaryModel == .onThisMac)
        #expect(!settings.canUseSummary(model))
        settings.cleanup.setAddress(here, for: .ollama)
        #expect(settings.summaryModel == .onThisMac && settings.summary.grant == nil)
        #expect(fixture.reopen().summaryModel == .onThisMac)
        #expect(settings.meetingWriters(grant: grant).allSatisfy { $0.provider == nil })
    }

    @Test("A server that moved while Morse wasn't looking is cleared at launch")
    func movedBetweenLaunches() throws {
        let settings = fixture.providers
        let here = settings.cleanup.address(for: .ollama)
        try #require(settings.selectSummary(.api(.ollama, "qwen", address: here)))
        fixture.defaults.set(["ollama": "https://example.org/v1"], forKey: "cleanupAddresses")
        #expect(fixture.reopen().summaryModel == .onThisMac)
        fixture.defaults.set(["ollama": here], forKey: "cleanupAddresses")
        #expect(fixture.reopen().summaryModel == .onThisMac)
    }

    @Test("Another model of the same account keeps the permission. Another provider, or off and on, is a new one.")
    func agreed() throws {
        let settings = fixture.providers
        try settings.saveKey("test", for: .api(.openAI))
        try settings.saveKey("test", for: .api(.anthropic))
        let summary = settings.summary
        #expect(summary.grant == nil)
        summary.use(Self.terra(settings))
        let first = try #require(summary.grant)
        summary.use(.api(.openAI, "gpt-6-luna", address: settings.cleanup.address(for: .openAI)))
        #expect(summary.grant == first)
        #expect(fixture.reopen().summary.grant == first)
        try settings.saveKey("replaced", for: .api(.openAI))
        #expect(summary.grant == first, "the permission is for the provider, not the key")
        #expect(settings.usingSameKey(as: .api(.openAI)) == ["Meeting summaries"])
        summary.use(.api(.anthropic, "claude-sonnet-5-6", address: settings.cleanup.address(for: .anthropic)))
        let second = try #require(summary.grant)
        #expect(second != first)
        summary.use(.onThisMac)
        #expect(summary.grant == nil && fixture.reopen().summary.grant == nil)
        summary.use(.api(.anthropic, "claude-sonnet-5-6", address: settings.cleanup.address(for: .anthropic)))
        #expect(summary.grant != nil && summary.grant != second)
    }

    @Test("What a model is like shows before its account's list has loaded")
    func purpose() throws {
        let settings = fixture.providers
        try settings.saveKey("test", for: .api(.openAI))
        try #require(settings.selectSummary(Self.terra(settings)))
        #expect(fixture.reopen().summaryModel.purpose == "Recommended for meeting summaries.")
        #expect(SummaryModel.plan(UUID(), "gpt-6.1-terra").purpose == "Recommended for meeting summaries.")
        #expect(SummaryModel.plan(UUID(), "other").purpose.isEmpty)
    }

    @Test("However many models an account lists, the Keychain is asked as often")
    func manyModels() async throws {
        func reads(_ count: Int) async throws -> (menu: Int, options: Int) {
            let fixture = ProviderFixture(), auth = try ChatGPTFixture()
            let settings = fixture.reopen(http: ProviderTestHTTP { try auth.respond($0) })
            let plan = try await Self.plan(in: settings, auth, models: (0..<count).map { "plan-\($0)" })
            try settings.saveKey("key", for: .api(.openRouter))
            settings.catalogs[.openRouter] = (0..<count).map { .init(id: "some/\($0)", name: "\($0)") }
            try #require(
                settings.selectSummary(
                    .api(.openRouter, "some/0", address: settings.cleanup.address(for: .openRouter))))
            let keys = fixture.keys
            let start = keys.reads.withLock { $0 }
            let online = settings.rewriteWriters.filter { $0.provider != nil }
            // OpenRouter lists hundreds, so only the picked one is offered.
            #expect(online.map(\.id) == (0..<count).map { "\(plan)/plan-\($0)" } + ["openrouter/some/0"])
            let menu = keys.reads.withLock { $0 }
            #expect(settings.summaryOptions(.api(.openRouter)).count == count)
            return (menu - start, keys.reads.withLock { $0 } - menu)
        }
        let few = try await reads(1), many = try await reads(200)
        #expect(few == many)
        #expect(many.options <= 2)
    }

    @Test("A review ticks everything but summaries that would leave the Mac, and keeps what the user changed")
    func startsTicked() async throws {
        let auth = try ChatGPTFixture()
        let settings = fixture.reopen(http: ProviderTestHTTP { try auth.respond($0) })
        let id = try await Self.plan(in: settings, auth, models: ["gpt-6-luna", "gpt-6.1-terra"])
        for provider in [CleanupProvider.openAI, .anthropic] {
            try settings.saveKey("test", for: .api(provider))
            let listed = provider.models + provider.summaryModels
            try await settings.load(.api(provider)) { listed.map { .init(id: $0.id, name: $0.name) } }
        }
        func ticked(_ item: ProviderItem, _ ticks: [ProviderTask: Bool] = [:]) -> [ProviderTask] {
            ModelPlan(settings.recommended(from: item), ticks: ticks, ready: { _ in true }).selected.map(\.task)
        }
        for item in [ProviderItem.chatGPT(id), .api(.openAI), .api(.anthropic)] {
            #expect(settings.recommended(from: item).map(\.task) == [.cleanup, .summaries])
            #expect(ticked(item) == [.cleanup])
            #expect(ticked(item, [.summaries: true]) == [.cleanup, .summaries])
            #expect(ticked(item, [.cleanup: false]).isEmpty)
        }
        #expect(ticked(.onDevice) == [.speech, .cleanup, .summaries], "nothing leaves the Mac")
    }

    // MARK: After connecting

    @Test("Connecting for a task goes back to it", arguments: ProviderTask.allCases)
    func backToTheTask(_ task: ProviderTask) throws {
        let settings = fixture.providers
        try settings.saveKey("test", for: .api(.gemini))
        #expect(settings.next(after: .api(.gemini), from: task, known: false) == .task(task))
        #expect(settings.next(after: .api(.gemini), from: task, known: true) == .task(task))
    }

    @Test("From Accounts, a new account is reviewed. One already here, or with nothing to change, isn't.")
    func afterAccounts() async throws {
        let auth = try ChatGPTFixture()
        let settings = fixture.reopen(http: ProviderTestHTTP { try auth.respond($0) })
        let id = try await Self.plan(in: settings, auth)
        let plan = ProviderItem.chatGPT(id)
        #expect(settings.next(after: plan, from: nil, known: false) == .review)
        #expect(settings.next(after: plan, from: nil, known: true) == .connection, "signing in again")
        try #require(settings.selectSummary(.plan(id, "gpt-6.1-terra")))
        #expect(settings.next(after: plan, from: nil, known: false) == .connection, "in use")

        let openAI = ProviderItem.api(.openAI)
        try settings.saveKey("test", for: openAI)
        #expect(settings.next(after: openAI, from: nil, known: false) == .review)
        #expect(settings.next(after: openAI, from: nil, known: true) == .connection, "a key saved again")
        try settings.saveKey("test", for: .api(.openRouter))
        #expect(settings.next(after: .api(.openRouter), from: nil, known: false) == .connection)
        try await settings.load(.chatGPT(id)) { [] }
        settings.selectSummary(.onThisMac)
        #expect(settings.next(after: plan, from: nil, known: false) == .connection, "nothing to recommend")
    }

    @Test("A key whose list won't load still sets up cleanup. A rejected one doesn't.")
    func listFails() async throws {
        let settings = fixture.providers
        let item = ProviderItem.api(.openAI)
        try settings.saveKey("test", for: item)
        await #expect(throws: (any Error).self) {
            try await settings.load(.openAI) { throw URLError(.notConnectedToInternet) }
        }
        #expect(settings.recommended(from: item).map(\.task) == [.cleanup])
        await #expect(throws: (any Error).self) { try await settings.load(.openAI) { throw AssistantError.badKey } }
        #expect(settings.recommended(from: item).isEmpty)
    }
}
