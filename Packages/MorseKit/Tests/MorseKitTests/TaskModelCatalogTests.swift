import Foundation
import MorseCore
import Testing

@testable import MorseChatGPT
@testable import MorseModels
@testable import MorseSpeech

@Suite @MainActor struct TaskModelCatalogTests {
    @Test(
        "A saved key survives reopening and stays unused until cleanup is selected",
        arguments: [CleanupProvider.openAI, .gemini])
    func unusedKey(_ provider: CleanupProvider) throws {
        let fixture = ProviderFixture()
        let settings = fixture.providers
        let item = ProviderItem.api(provider)
        #expect(!settings.visibleProviders.contains(item))
        #expect(settings.problem(item) == nil)
        try settings.saveKey("test", for: item)
        let reopened = fixture.reopen()
        #expect(reopened.usedFor(item).isEmpty)
        #expect(reopened.hasKey(item))
        let model = try #require(provider.models.first)
        #expect(reopened.selectCleanup(provider, model: model.id, address: reopened.cleanup.address(for: provider)))
        #expect(reopened.usedFor(item) == ["Cleanup"])
    }

    @Test("Local offers speech and cleanup before downloading anything, even without Apple Intelligence")
    func localDefaults() {
        let fixture = ProviderFixture()
        let settings = fixture.providers
        #expect(
            settings.recommended(from: .onDevice, appleAvailable: false) == [
                .speech(.standard), .localCleanup(.downloaded), .summary(.onThisMac),
            ])
        #expect(settings.recommended(from: .onDevice, appleAvailable: true)[1] == .localCleanup(.apple))
        #expect(!settings.cleanup.enabled)
        #expect(settings.items(for: .speech) == [.onDevice])
        #expect(!settings.items(for: .cleanup).contains(.api(.ollama)))
        #expect(settings.options(.onDevice, for: .polish).isEmpty)
    }

    @Test("Other providers… offers only what can be added for the task: nothing for speech")
    func addable() {
        let settings = ProviderFixture().providers
        #expect(settings.addable(for: .speech).isEmpty)
        #expect(settings.addable(for: .cleanup).contains(.api(.openAI)))
        #expect(settings.addable(for: .polish).isEmpty)
        #expect(!settings.addable(for: nil).contains(.onDevice))
    }

    @Test("Plan defaults use the account’s available models, are scoped to text tasks and never commit a change")
    func planDefaults() async throws {
        let fixture = ProviderFixture()
        let auth = try ChatGPTFixture()
        let settings = fixture.reopen(http: ProviderTestHTTP { try auth.respond($0) })
        let account = try await settings.accounts.providers.chatGPT.complete(
            auth.attempt, callback: auth.callback, returning: nil)
        let id = account.id
        let plan = ProviderConnection.chatGPT(id)
        #expect(settings.recommended(from: plan.item).isEmpty)
        try await settings.load(plan) {
            [.init(id: "gpt-6.1-terra", name: "Terra"), .init(id: "gpt-6-luna", name: "Luna")]
        }
        #expect(
            settings.recommended(from: plan.item) == [
                .planCleanup(id, "gpt-6-luna"), .summary(.plan(id, "gpt-6.1-terra")),
            ])
        try await settings.load(plan) { [.init(id: "custom", name: "Custom")] }
        #expect(settings.recommended(from: plan.item).map(\.id) == ["custom"])
        #expect(!settings.items(for: .cleanup).contains(.chatGPT(nil)))
        #expect(!settings.cleanup.enabled)
    }

    @Test("API defaults follow the account's catalog and leave manual selection available")
    func restricted() async throws {
        let fixture = ProviderFixture()
        let settings = fixture.providers
        try settings.saveKey("test", for: .api(.openAI))
        let luna = CleanupModel.gptLuna.id
        try await settings.load(.openAI) { [.init(id: luna, name: "Luna")] }
        #expect(settings.recommended(from: .api(.openAI)).map(\.id) == [luna])
        try await settings.load(.openAI) { [] }
        #expect(settings.recommended(from: .api(.openAI)).isEmpty)
        #expect(settings.selectCleanup(.openAI, model: "manual", address: settings.cleanup.address(for: .openAI)))
    }

    @Test("A preset can use a remote host. Review names that host rather than this Mac")
    func serverName() throws {
        let fixture = ProviderFixture()
        let settings = fixture.providers
        let server = ProviderItem.api(.ollama)
        #expect(settings.title(server) == "Ollama")
        settings.cleanup.setAddress("https://example.org/v1", for: .ollama)
        try settings.saveKey("test", for: server)
        #expect(settings.title(server) == "example.org")
        #expect(settings.status(server) == "Key saved")
    }

    @Test("A blank model cannot pass review or apply")
    func blankModel() throws {
        let fixture = ProviderFixture()
        let settings = fixture.providers
        try settings.saveKey("test", for: .api(.openAI))
        let address = settings.cleanup.address(for: .openAI)
        #expect(!settings.isValid(.cleanup(.openAI, "  ", address)))
        #expect(!settings.selectCleanup(.openAI, model: "  ", address: address))
    }

    @Test("Existing credentials add only compatible tasks. Servers are opt-in.")
    func configured() throws {
        let fixture = ProviderFixture()
        let settings = fixture.providers
        try settings.saveKey("one", for: .api(.openAI))
        try settings.saveKey("two", for: .api(.gemini))
        #expect(settings.items(for: .cleanup).contains(.api(.gemini)))
        #expect(settings.recommended(from: .api(.openAI)).map(\.task) == [.cleanup])
        #expect(settings.recommended(from: .api(.gemini)).map(\.task) == [.cleanup])
    }

    @Test("A cleanup model that went away is named, and never touches speech")
    func taskProblems() async throws {
        let fixture = ProviderFixture()
        let settings = fixture.providers
        settings.cleanup.use(.onDevice, model: LocalTextModel.downloaded.rawValue)
        #expect(settings.problem(for: .cleanup) == "Download OpenWhispr Text Edit 0.8B")
        #expect(settings.problem(for: .speech) == nil)
        let auth = try ChatGPTFixture()
        let connected = fixture.reopen(http: ProviderTestHTTP { try auth.respond($0) })
        let id = try await auth.select(in: connected).id
        let source = ProviderConnection.chatGPT(id)
        try await connected.load(source) { [.init(id: "active", name: "Active"), .init(id: "quick", name: "Quick")] }
        try #require(connected.selectPlanCleanup(id, model: "quick"))
        try await connected.load(source) { [.init(id: "quick", name: "Quick")] }
        #expect(connected.problem(for: .cleanup) == nil)
        try await connected.load(source) { [] }
        #expect(connected.problem(for: .cleanup) == "Choose a model")
    }
}
