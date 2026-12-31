import Foundation
import Testing

@testable import MorseModels

@MainActor @Suite(.serialized) struct ClaudeCLISetupTests {
    @Test(
        "Resume only the exact reviewed Claude.ai destination",
        arguments: ["same", "changed", "off", "stable", "retired"])
    func resume(_ scenario: String) async throws {
        let folder = TestFolder()
        defer { _ = folder }
        let status =
            #"{"loggedIn":true,"authMethod":"claude.ai","apiProvider":"firstParty","email":"first@example.invalid","orgId":"private-org"}"#
        let cli = try ClaudeFixture(folder, status: status)
        try cli.install(in: folder)
        let fixture = ProviderFixture()
        let settings = fixture.providers
        settings.accounts.offerInstalledClaudeCode(home: folder.url, systemRoot: folder.url, environment: [:])
        try await settings.load(.claudeCLI)
        try #require(settings.selectClaude("claude-test"))
        let record = try #require(fixture.defaults.dictionary(forKey: ProviderSettings.claudeChoiceKey))
        #expect(!String(describing: record).contains("first@example.invalid"))
        if scenario == "off" { settings.selectClaude("") }
        if scenario == "stable" { settings.setClaudeCodeAvailable(false) }
        if scenario == "retired" {
            try await settings.load(.claudeCLI) { [ProviderModel(id: "other", name: "Other", operations: [.polish])] }
        }
        if scenario == "changed" {
            try status.replacingOccurrences(of: "first@", with: "second@").write(
                to: cli.root.appending(path: "newStatus"), atomically: true, encoding: .utf8)
        }
        let next = fixture.reopen()
        next.accounts.offerInstalledClaudeCode(home: folder.url, systemRoot: folder.url, environment: [:])
        await next.restoreClaudeChoice()
        #expect((next.accounts.claudeModel == "claude-test") == (scenario == "same"))
        #expect(try cli.lines("statusChecks").count == (["same", "changed"].contains(scenario) ? 2 : 1))
        #expect(try cli.userFrames().isEmpty)
    }

    @Test(
        "A Claude Code model picked for the Assistant still polishes, unless it was paused",
        arguments: ["claudeCLI", "paused.claudeCLI", "openAI"])
    func assistantChoice(_ brain: String) async throws {
        let folder = TestFolder()
        defer { _ = folder }
        let cli = try ClaudeFixture(
            folder,
            status:
                #"{"loggedIn":true,"authMethod":"claude.ai","apiProvider":"firstParty","email":"first@example.invalid","orgId":"org"}"#
        )
        try cli.install(in: folder)
        let fixture = ProviderFixture()
        let settings = fixture.providers
        settings.accounts.offerInstalledClaudeCode(home: folder.url, systemRoot: folder.url, environment: [:])
        try await settings.load(.claudeCLI)
        try #require(settings.selectClaude("claude-test"))
        let record = try #require(fixture.defaults.dictionary(forKey: ProviderSettings.claudeChoiceKey))
        fixture.defaults.removeObject(forKey: ProviderSettings.claudeChoiceKey)
        fixture.defaults.set(record, forKey: ProviderSettings.sharedClaudeChoiceKey)
        fixture.defaults.set(brain, forKey: "assistantBrain")
        let next = fixture.reopen()
        next.accounts.offerInstalledClaudeCode(home: folder.url, systemRoot: folder.url, environment: [:])
        await next.restoreClaudeChoice()
        #expect(next.accounts.claudeModel == (brain == "claudeCLI" ? "claude-test" : ""))
        #expect(try cli.lines("statusChecks").count == (brain == "claudeCLI" ? 2 : 1))
        // Once restored, it's saved under its own name.
        #expect(
            (fixture.defaults.dictionary(forKey: ProviderSettings.claudeChoiceKey) != nil) == (brain == "claudeCLI"))
    }

    @Test("Explicit browser login uses the selected CLI method and sends no task")
    func login() async throws {
        let folder = TestFolder()
        defer { _ = folder }
        let cli = try ClaudeFixture(
            folder,
            check: """
                if [ "$1" = auth ] && [ "$2" = login ]; then
                    test "$3" = "--claudeai"
                    touch "$dir/logged-in"
                    exit 0
                fi
                test -f "$dir/logged-in" || exit 1
                """)
        try cli.install(in: folder)
        let fixture = ProviderFixture()
        let settings = fixture.providers
        settings.offersClaudeSetup = true
        settings.accounts.offerInstalledClaudeCode(home: folder.url, systemRoot: folder.url, environment: [:])
        await #expect(throws: CLIError.signIn) { try await settings.load(.claudeCLI) }
        try await settings.loginToClaude()
        try await settings.load(.claudeCLI)
        #expect(!settings.canRememberClaude)
        #expect(settings.accounts.claudeModel.isEmpty)
        #expect(try cli.userFrames().isEmpty)
        settings.setClaudeCodeAvailable(false)
        await #expect(throws: CancellationError.self) { try await settings.loginToClaude() }
    }

    @Test("Someone signed in for API billing can sign in with Claude.ai instead, without restarting Morse")
    func replacesLogin() async throws {
        let folder = TestFolder()
        defer { _ = folder }
        let cli = try ClaudeFixture(
            folder,
            // Leaves the fixture's quotes, so the script picks the account when it runs.
            account:
                #"'"$(cat "$dir/newAccount" 2>/dev/null || echo '{"apiProvider":"firstParty","apiKeySource":"/login managed key"}')"'"#,
            check: """
                if [ "$1" = auth ] && [ "$2" = login ]; then
                    echo '{"loggedIn":true,"authMethod":"claude.ai","apiProvider":"firstParty"}' > "$dir/newStatus"
                    echo '{"tokenSource":"claude.ai","apiProvider":"firstParty"}' > "$dir/newAccount"
                    exit 0
                fi
                """,
            status: #"{"loggedIn":true,"authMethod":"api_key","apiProvider":"firstParty"}"#)
        try cli.install(in: folder)
        let settings = ProviderFixture().providers
        settings.offersClaudeSetup = true
        settings.accounts.offerInstalledClaudeCode(home: folder.url, systemRoot: folder.url, environment: [:])
        try await settings.load(.claudeCLI)
        #expect(!settings.selectClaude("claude-test"))
        try await settings.loginToClaude()
        // Nothing counts until the new sign-in has been checked.
        #expect(!settings.selectClaude("claude-test"))
        try await settings.load(.claudeCLI)
        #expect(settings.claudeSignInProblem == nil)
        #expect(settings.selectClaude("claude-test"))
        #expect(try cli.userFrames().isEmpty)
    }

    @Test("An unsigned download cannot be installed")
    func installer() throws {
        let folder = TestFolder()
        let binary = try folder.executable("bin/claude", "#!/bin/sh\nexit 0")
        #expect(throws: CLIError.incompatible) { try ClaudeInstaller.verify(binary) }
    }
}
