import Foundation
import MorseSpeech
import Testing

@testable import MorseModels

@Suite @MainActor struct ClaudeCLIProviderTests {
    @Test("Loading CLI models leaves an active Anthropic API choice and key alone")
    func existingAPI() async throws {
        let fixture = ProviderFixture()
        let settings = fixture.providers
        try settings.saveKey("synthetic", for: .api(.anthropic))
        let api = try #require(settings.assistantOptions(.api(.anthropic)).first)
        #expect(settings.select(api))
        let accounts = fixture.keys.accounts
        let scratch = TestFolder()
        defer { _ = scratch }
        let cli = try ClaudeFixture(scratch)
        try cli.install(in: scratch)
        settings.assistant.offerInstalledClaudeCode(home: scratch.url, systemRoot: scratch.url, environment: [:])
        #expect(!cli.launched)
        try await settings.load(.claudeCLI)
        #expect(settings.assistant.selection == api)
        try Data("{}".utf8).write(to: cli.root.appending(path: "newStatus"))
        await #expect(throws: AssistantError.self) { try await settings.load(.claudeCLI) }
        #expect(settings.claudeSignInMethod == nil)
        #expect(settings.assistantOptions(.claudeCLI).isEmpty)
        #expect(settings.assistant.selection == api)
        #expect(fixture.reopen().assistant.selection == api)
        #expect(!settings.quickItems.contains(.claudeCLI))
        #expect(fixture.keys.accounts == accounts)
    }

    @Test("A changed login refuses the selected Claude Code task even with a working API choice saved")
    func noFallback() async throws {
        let fixture = ProviderFixture()
        let settings = fixture.providers
        try settings.saveKey("synthetic", for: .api(.anthropic))
        let api = try #require(settings.assistantOptions(.api(.anthropic)).first)
        #expect(settings.select(api))
        let previous = try settings.assistant.makePlanner()
        #expect(previous.task("current", withHistory: "prior and current") == "prior and current")
        let scratch = TestFolder()
        defer { _ = scratch }
        let cli = try ClaudeFixture(scratch)
        try cli.install(in: scratch)
        settings.assistant.offerInstalledClaudeCode(home: scratch.url, systemRoot: scratch.url, environment: [:])
        try await settings.load(.claudeCLI)
        let choice = try #require(settings.assistantOptions(.claudeCLI).first)
        #expect(settings.select(choice))
        let planner = try settings.assistant.makePlanner()
        #expect(planner.provider == "Claude Code")
        let status = #"{"loggedIn":true,"authMethod":"api_key","apiProvider":"firstParty"}"#
        try Data(status.utf8).write(to: cli.root.appending(path: "newStatus"))
        await #expect(throws: CLIError.changed) {
            for try await _ in planner.plan(ClaudeCLITests.turn) { Issue.record("Unexpected reply") }
        }
        #expect(try cli.userFrames().isEmpty)
        #expect(settings.assistant.selection == choice)
        #expect(settings.assistant.model(for: .anthropic) == api.modelID)
        #expect(settings.quickItems.isEmpty)
        #expect(settings.select(api))
    }

    @Test("Selecting Claude Code suspends Live and preserves the saved shortcut behavior")
    func singleRequestsOnly() async throws {
        let fixture = ProviderFixture()
        let settings = fixture.providers
        let assistant = settings.assistant
        try settings.saveKey("synthetic", for: .api(.openAI))
        let api = try #require(settings.assistantOptions(.api(.openAI)).first)
        try #require(settings.select(api))
        assistant.liveEnabled = true
        let scratch = TestFolder()
        defer { _ = scratch }
        let cli = try ClaudeFixture(scratch)
        try cli.install(in: scratch)
        assistant.offerInstalledClaudeCode(home: scratch.url, systemRoot: scratch.url, environment: [:])
        try await settings.load(.claudeCLI)
        #expect(assistant.liveEnabled)
        let choice = try #require(settings.assistantOptions(.claudeCLI).first)
        try #require(settings.select(choice))
        try #require(!assistant.liveEnabled)
        #expect(!settings.usedFor(.api(.openAI)).contains("Live Mode"))
        #expect(throws: LiveFailure.access) {
            try assistant.beginLive(permitted: { false }, report: { _ in Issue.record("Unexpected Live event") })
        }
        #expect(try cli.userFrames().isEmpty)
        #expect(fixture.defaults.bool(forKey: "assistantLiveEnabled"))
        let reopened = fixture.reopen()
        #expect(!reopened.assistant.isOn)
        #expect(!reopened.assistant.liveEnabled)
        try #require(reopened.select(api))
        #expect(reopened.assistant.liveEnabled)
        try #require(settings.select(api))
        #expect(assistant.liveEnabled)
        assistant.liveEnabled = false
        try #require(settings.select(choice))
        try #require(settings.select(api))
        #expect(!assistant.liveEnabled)
    }

    @Test("A failed refresh keeps the selected row visible and a paused model cannot bypass review")
    func paused() async throws {
        let fixture = ProviderFixture()
        let settings = fixture.providers
        let scratch = TestFolder()
        defer { _ = scratch }
        let cli = try ClaudeFixture(scratch)
        try cli.install(in: scratch)
        settings.assistant.offerInstalledClaudeCode(home: scratch.url, systemRoot: scratch.url, environment: [:])
        try await settings.load(.claudeCLI)
        let choice = try #require(settings.assistantOptions(.claudeCLI).first)
        try #require(settings.select(choice))
        let status = cli.root.appending(path: "newStatus")
        try Data("{}".utf8).write(to: status)
        await #expect(throws: AssistantError.self) { try await settings.load(.claudeCLI) }
        #expect(settings.assistant.selection == choice)
        #expect(settings.visibleProviders.contains(.claudeCLI))
        #expect(settings.claudeSignInMethod == nil)
        #expect(settings.assistantOptions(.claudeCLI).isEmpty)
        settings.assistant.pause()
        #expect(settings.assistant.pausedSelection == nil)
        let reopened = fixture.reopen()
        try FileManager.default.removeItem(at: status)
        reopened.assistant.offerInstalledClaudeCode(home: scratch.url, systemRoot: scratch.url, environment: [:])
        try await reopened.load(.claudeCLI)
        #expect(reopened.assistant.pausedSelection == nil)
        #expect(!reopened.assistant.isOn)
        #expect(reopened.assistant.model(for: .claudeCLI) == choice.modelID)
        #expect(try cli.userFrames().isEmpty)
    }

    @Test("Claude Code needs an installation, a fresh catalog and explicit selection after each launch")
    func selection() async throws {
        let fixture = ProviderFixture()
        fixture.defaults.set("claudeCode", forKey: "assistantBrain")
        let settings = fixture.providers
        let item = ProviderItem.claudeCLI
        #expect(item.name == "Claude Code")
        let choice = ModelSelection(connection: .claudeCLI, modelID: "claude-test")
        #expect(!settings.all.contains(item))
        #expect(!settings.select(choice))
        #expect(settings.assistant.cutBrain == "Claude Code")
        #expect(!settings.assistant.isOn)
        #expect(throws: AssistantError.self) { try settings.assistant.providers.planner(for: choice) }
        let scratch = TestFolder()
        defer { _ = scratch }
        let cli = try ClaudeFixture(
            scratch,
            answer: """
                echo '{"type":"system","subtype":"init","model":"claude-test","tools":[],"plugins":[],"skills":[],"mcp_servers":[]}'
                echo '{"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"text_delta","text":"done"}}}'
                echo '{"type":"result","subtype":"success","is_error":false,"stop_reason":"end_turn"}'
                """)
        try cli.install(in: scratch)
        settings.assistant.offerInstalledClaudeCode(home: scratch.url, systemRoot: scratch.url, environment: [:])
        #expect(!cli.launched)
        #expect(settings.all.contains(item))
        #expect(settings.addable(for: .assistant).contains(item))
        #expect(!settings.addable(for: .cleanup).contains(item))
        #expect(!settings.visibleProviders.contains(item))
        #expect(settings.assistant.claudeCodePath == scratch.url.appending(path: ".local/bin/claude").path)
        #expect(!settings.select(choice))
        #expect(settings.keyAccount(for: item) == nil)
        #expect(item != .api(.anthropic))
        #expect(!item.supportsModel(.cleanup) && !item.supportsModel(.decisions))
        #expect(settings.claudeSignInMethod == nil)
        try await settings.load(.claudeCLI)
        #expect(settings.claudeSignInMethod == "Claude.ai")
        #expect(!settings.assistant.isOn)
        #expect(settings.assistantOptions(item) == [choice])
        #expect(settings.models(.claudeCLI, for: .cleanup).isEmpty)
        await #expect(throws: AssistantError.badModel) { try await settings.load(.claudeCLI, for: .cleanup) }
        await #expect(throws: AssistantError.badModel) { try await settings.load(.claudeCLI, for: .decisions) }
        #expect(try cli.lines("input").count == 3)
        #expect(!settings.select(.init(connection: .claudeCLI, modelID: "other")))
        #expect(settings.select(choice))
        #expect(settings.assistant.selection == choice)
        #expect(!settings.cleanup.enabled)
        let planner = try settings.assistant.makePlanner()
        var reply = ""
        for try await part in planner.plan(.init(instructions: "Grammar", text: "Synthetic", frame: nil)) {
            reply += part
        }
        #expect(reply == "done")
        #expect(fixture.keys.accounts.isEmpty)
        #expect(fixture.defaults.string(forKey: "assistantBrain") == "claudeCLI")
        let reopened = fixture.reopen()
        #expect(!reopened.assistant.isOn)
        #expect(reopened.assistant.selection == nil)
        #expect(reopened.assistant.model(for: .claudeCLI) == "claude-test")
        #expect(!reopened.all.contains(item))
        #expect(!reopened.select(choice))
        #expect(throws: AssistantError.self) { try reopened.assistant.makePlanner() }
        await #expect(throws: AssistantError.self) { try await reopened.load(.claudeCLI) }
        #expect(try cli.userFrames().count == 1)
        reopened.assistant.offerInstalledClaudeCode(home: scratch.url, systemRoot: scratch.url, environment: [:])
        #expect(!reopened.select(choice))
        #expect(!reopened.assistant.isOn)
        try await reopened.load(.claudeCLI)
        #expect(!reopened.assistant.isOn)
        #expect(reopened.select(choice))
        #expect(try cli.userFrames().count == 1)
    }
}
