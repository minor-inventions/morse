import Foundation
import Testing

@testable import MorseModels

@MainActor @Suite(.serialized) struct ClaudeCLISetupTests {
    @Test(
        "Resume only the exact reviewed Claude.ai destination",
        arguments: ["same", "changed", "paused", "stable", "model"])
    func resume(_ scenario: String) async throws {
        let folder = TestFolder()
        defer { _ = folder }
        let status =
            #"{"loggedIn":true,"authMethod":"claude.ai","apiProvider":"firstParty","email":"first@example.invalid","orgId":"private-org"}"#
        let cli = try ClaudeFixture(folder, status: status)
        try cli.install(in: folder)
        let fixture = ProviderFixture()
        let settings = fixture.providers
        settings.assistant.offerInstalledClaudeCode(home: folder.url, systemRoot: folder.url, environment: [:])
        try await settings.load(.claudeCLI)
        let choice = try #require(settings.assistantOptions(.claudeCLI).first)
        try #require(settings.select(choice))
        let record = try #require(fixture.defaults.dictionary(forKey: ProviderSettings.claudeChoiceKey))
        #expect(!String(describing: record).contains("first@example.invalid"))
        if scenario == "paused" { settings.assistant.pause() }
        if scenario == "stable" { settings.setClaudeCodeAvailable(false) }
        if scenario == "model" { settings.assistant.cloudModel = "different" }
        if scenario == "changed" {
            try status.replacingOccurrences(of: "first@", with: "second@").write(
                to: cli.root.appending(path: "newStatus"), atomically: true, encoding: .utf8)
        }
        let next = fixture.reopen()
        next.assistant.offerInstalledClaudeCode(home: folder.url, systemRoot: folder.url, environment: [:])
        await next.restoreClaudeChoice()
        #expect(next.assistant.isOn == (scenario == "same"))
        #expect(try cli.lines("statusChecks").count == (["same", "changed"].contains(scenario) ? 2 : 1))
        #expect(try cli.userFrames().isEmpty)
    }

    @Test("Explicit browser login uses the selected CLI method and sends no task", arguments: [true, false])
    func login(console: Bool) async throws {
        let folder = TestFolder()
        defer { _ = folder }
        let cli = try ClaudeFixture(
            folder,
            check: """
                if [ "$1" = auth ] && [ "$2" = login ]; then
                    test "$3" = "\(console ? "--console" : "--claudeai")"
                    touch "$dir/logged-in"
                    exit 0
                fi
                test -f "$dir/logged-in" || exit 1
                """)
        try cli.install(in: folder)
        let fixture = ProviderFixture()
        let settings = fixture.providers
        settings.offersClaudeSetup = true
        settings.assistant.offerInstalledClaudeCode(home: folder.url, systemRoot: folder.url, environment: [:])
        await #expect(throws: CLIError.signIn) { try await settings.load(.claudeCLI) }
        try await settings.loginToClaude(console: console)
        try await settings.load(.claudeCLI)
        #expect(!settings.canRememberClaude)
        #expect(!settings.assistant.isOn)
        #expect(try cli.userFrames().isEmpty)
        settings.setClaudeCodeAvailable(false)
        await #expect(throws: CancellationError.self) { try await settings.loginToClaude(console: console) }
    }

    @Test("An unsigned download cannot be installed")
    func installer() throws {
        let folder = TestFolder()
        let binary = try folder.executable("bin/claude", "#!/bin/sh\nexit 0")
        #expect(throws: CLIError.incompatible) { try ClaudeInstaller.verify(binary) }
    }
}
