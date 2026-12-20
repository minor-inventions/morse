import Foundation
import Testing

@testable import MorseChatGPT
@testable import MorseModels

/// An assistant saved as Codex, Claude Code or Antigravity before they were cut.
@MainActor
@Suite struct CutBrainTests {
    private let test = ProviderFixture()

    private func save(_ brain: String) {
        test.defaults.set(brain, forKey: "assistantBrain")
        test.defaults.set(brain, forKey: "assistantCloud")
    }

    private func unexpected(_: ProviderConnection) -> [ProviderModel] {
        Issue.record("No model list to load")
        return []
    }

    @Test("Codex moves to a signed-in ChatGPT plan with the recommended model, and the move sticks")
    func movesToChatGPT() async throws {
        let fixture = try ChatGPTFixture()
        let http = ProviderTestHTTP { try fixture.respond($0) }
        let first = test.reopen(http: http)
        let account = try await first.assistant.providers.chatGPT.complete(
            fixture.attempt, callback: fixture.callback, returning: nil)
        #expect(first.assistant.chatGPTIDs == [account.id])
        save("codex")
        let settings = test.reopen(http: http)
        #expect(settings.assistant.cutBrain == "Codex" && !settings.assistant.isOn)
        let models = [ProviderModel(id: "other", name: "Other"), .init(id: CleanupModel.gptTerra.id, name: "Terra")]
        #expect(await settings.moveCutBrain { _ in models })
        let moved = ModelSelection(connection: .chatGPT(account.id), modelID: CleanupModel.gptTerra.id)
        #expect(settings.assistant.selection == moved && settings.assistant.isOn)
        #expect(settings.assistant.cutBrain == nil)
        let next = test.reopen()
        #expect(next.assistant.selection == moved && next.assistant.cutBrain == nil)
    }

    @Test("Codex without ChatGPT stays off and says why until something else is picked")
    func staysOff() async throws {
        save("codex")
        let settings = test.reopen()
        #expect(await settings.moveCutBrain(fetch: unexpected))
        #expect(settings.assistant.cutBrain == "Codex" && !settings.assistant.isOn)
        #expect(test.reopen().assistant.cutBrain == "Codex")
        try settings.saveKey("fixture", for: .api(.openAI))
        #expect(settings.select(ModelSelection(connection: .openAI, modelID: CleanupModel.gptLuna.id)))
        #expect(settings.assistant.cutBrain == nil && test.reopen().assistant.cutBrain == nil)
    }

    @Test("A plan whose models don't load leaves it for the next launch")
    func retriesWhenOffline() async throws {
        let fixture = try ChatGPTFixture()
        let http = ProviderTestHTTP { try fixture.respond($0) }
        let first = test.reopen(http: http)
        let account = try await first.assistant.providers.chatGPT.complete(
            fixture.attempt, callback: fixture.callback, returning: nil)
        #expect(first.assistant.chatGPTIDs == [account.id])
        save("codex")
        let settings = test.reopen(http: http)
        #expect(!(await settings.moveCutBrain { _ in throw AssistantError.offline }))
        #expect(settings.assistant.cutBrain == "Codex" && !settings.assistant.isOn)
    }

    @Test(
        "Claude Code and Antigravity never move to another company's plan: they stay off with the line",
        arguments: [("claudeCode", "Claude Code"), ("antigravity", "Antigravity")])
    func otherCompaniesStayOff(saved: String, name: String) async throws {
        let fixture = try ChatGPTFixture()
        let http = ProviderTestHTTP { try fixture.respond($0) }
        let first = test.reopen(http: http)
        let account = try await first.assistant.providers.chatGPT.complete(
            fixture.attempt, callback: fixture.callback, returning: nil)
        #expect(first.assistant.chatGPTIDs == [account.id])
        save(saved)
        let settings = test.reopen(http: http)
        #expect(await settings.moveCutBrain(fetch: unexpected))
        #expect(settings.assistant.cutBrain == name && !settings.assistant.isOn)
        #expect(test.reopen().assistant.cutBrain == name)
    }

    @Test("One the user had turned off stays off, with the line, even with a plan signed in")
    func pausedStaysOff() async throws {
        let fixture = try ChatGPTFixture()
        let http = ProviderTestHTTP { try fixture.respond($0) }
        let first = test.reopen(http: http)
        let account = try await first.assistant.providers.chatGPT.complete(
            fixture.attempt, callback: fixture.callback, returning: nil)
        #expect(first.assistant.chatGPTIDs == [account.id])
        test.defaults.set("paused.codex", forKey: "assistantBrain")
        test.defaults.set("codex", forKey: "assistantCloud")
        let settings = test.reopen(http: http)
        #expect(await settings.moveCutBrain(fetch: unexpected))
        #expect(settings.assistant.cutBrain == "Codex" && !settings.assistant.isOn)
    }

    @Test("Any other saved assistant is left alone")
    func othersUntouched() async {
        save("local")
        let settings = test.reopen()
        #expect(settings.assistant.cutBrain == nil)
        #expect(await settings.moveCutBrain(fetch: unexpected))
    }
}
