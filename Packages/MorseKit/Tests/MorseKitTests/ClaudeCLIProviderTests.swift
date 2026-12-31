import Foundation
import Testing

@testable import MorseDictation
@testable import MorseModels

@Suite(.serialized) @MainActor struct ClaudeCLIProviderTests {
    @Test("Claude Code never touches the Anthropic API key, or the cleanup that uses it")
    func existingAPI() async throws {
        let fixture = ProviderFixture()
        let settings = fixture.providers
        try settings.saveKey("synthetic", for: .api(.anthropic))
        let model = try #require(CleanupProvider.anthropic.models.first).id
        let address = settings.cleanup.address(for: .anthropic)
        try #require(settings.selectCleanup(.anthropic, model: model, address: address))
        let accounts = fixture.keys.accounts
        let scratch = TestFolder()
        defer { _ = scratch }
        let cli = try ClaudeFixture(scratch)
        try cli.install(in: scratch)
        settings.accounts.offerInstalledClaudeCode(home: scratch.url, systemRoot: scratch.url, environment: [:])
        #expect(!cli.launched)
        try await settings.load(.claudeCLI)
        #expect(settings.selectClaude("claude-test"))
        try Data("{}".utf8).write(to: cli.root.appending(path: "newStatus"))
        await #expect(throws: AssistantError.self) { try await settings.load(.claudeCLI) }
        #expect(settings.claudeSignInMethod == nil)
        #expect(settings.models(.claudeCLI, for: .polish).isEmpty)
        #expect(settings.cleanup.source == .api(.anthropic) && settings.cleanup.model == model)
        #expect(fixture.reopen().cleanup.source == .api(.anthropic))
        #expect(fixture.keys.accounts == accounts)
    }

    @Test("A changed login refuses to polish, even with a working API key saved")
    func noFallback() async throws {
        let settings = ProviderFixture().providers
        try settings.saveKey("synthetic", for: .api(.anthropic))
        let scratch = TestFolder()
        defer { _ = scratch }
        let cli = try ClaudeFixture(scratch)
        try cli.install(in: scratch)
        settings.accounts.offerInstalledClaudeCode(home: scratch.url, systemRoot: scratch.url, environment: [:])
        try await settings.load(.claudeCLI)
        try #require(settings.selectClaude("claude-test"))
        let status = #"{"loggedIn":true,"authMethod":"api_key","apiProvider":"firstParty"}"#
        try Data(status.utf8).write(to: cli.root.appending(path: "newStatus"))
        await #expect(throws: CLIError.changed) {
            try await settings.polishDictation("um hello", revision: settings.accounts.claudeRevision)
        }
        #expect(try cli.userFrames().isEmpty)
        #expect(settings.accounts.claudeModel == "claude-test")
    }

    @Test("A failed refresh keeps the picked model listed but can't use it")
    func failedRefresh() async throws {
        let settings = ProviderFixture().providers
        let scratch = TestFolder()
        defer { _ = scratch }
        let cli = try ClaudeFixture(scratch)
        try cli.install(in: scratch)
        settings.accounts.offerInstalledClaudeCode(home: scratch.url, systemRoot: scratch.url, environment: [:])
        try await settings.load(.claudeCLI)
        try #require(settings.selectClaude("claude-test"))
        #expect(settings.claudePolishModel == "claude-test")
        try Data("{}".utf8).write(to: cli.root.appending(path: "newStatus"))
        await #expect(throws: AssistantError.self) { try await settings.load(.claudeCLI) }
        #expect(settings.accounts.claudeModel == "claude-test" && settings.claudePolishModel == nil)
        #expect(settings.configured.contains(.claudeCLI))
        #expect(try cli.userFrames().isEmpty)
    }

    @Test("Claude Code needs an installation, a fresh catalog and an explicit choice, and never cleans up")
    func selection() async throws {
        let fixture = ProviderFixture()
        let settings = fixture.providers
        let item = ProviderItem.claudeCLI
        #expect(item.name == "Claude Code")
        #expect(!settings.all.contains(item))
        #expect(!settings.selectClaude("claude-test"))
        let scratch = TestFolder()
        defer { _ = scratch }
        let cli = try ClaudeFixture(scratch)
        try cli.install(in: scratch)
        settings.accounts.offerInstalledClaudeCode(home: scratch.url, systemRoot: scratch.url, environment: [:])
        #expect(!cli.launched)
        #expect(settings.all.contains(item) && !settings.configured.contains(item))
        #expect(settings.accounts.claudeCodePath == scratch.url.appending(path: ".local/bin/claude").path)
        #expect(!settings.selectClaude("claude-test"))
        #expect(settings.keyAccount(for: item) == nil)
        #expect(item.supportsModel(.polish) && !item.supportsModel(.cleanup))
        try await settings.load(.claudeCLI)
        #expect(settings.claudeSignInMethod == "Claude.ai")
        #expect(settings.models(.claudeCLI, for: .polish).map(\.id) == ["claude-test"])
        #expect(settings.models(.claudeCLI, for: .cleanup).isEmpty)
        #expect(settings.accounts.claudeModel.isEmpty)
        #expect(try cli.lines("input").count == 3)
        #expect(!settings.selectClaude("other"))
        #expect(settings.selectClaude("claude-test"))
        #expect(settings.usedFor(item) == ["Polish with Claude"])
        #expect(!settings.cleanup.enabled)
        #expect(fixture.keys.accounts.isEmpty)
        let reopened = fixture.reopen()
        #expect(reopened.accounts.claudeModel.isEmpty)
        #expect(!reopened.all.contains(item))
        await #expect(throws: AssistantError.self) { try await reopened.load(.claudeCLI) }
    }
}
