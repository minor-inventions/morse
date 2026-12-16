import Foundation
import Testing

@testable import MorseModels

@Suite @MainActor struct ProviderDiscoveryTests {
    @Test("Only signed-in or already configured agents appear, without choosing models or contacting a provider")
    func discovery() async throws {
        let fixture = ProviderFixture()
        let settings = fixture.providers
        await settings.discover { item in item == .codex ? .signedIn : .installed }
        #expect(settings.configured == [.codex])
        #expect(settings.status(.codex) == "Signed in on this Mac")
        #expect(settings.hasAgentLogin(.codex))
        #expect(!settings.hasAgentLogin(.claudeCode))
        #expect(settings.status(.claudeCode) == "Installed")
        #expect(settings.assistantOptions(.codex).isEmpty)
        #expect(!settings.assistant.isOn && !settings.cleanup.enabled)
        #expect(settings.catalogs.isEmpty && fixture.keys.accounts.isEmpty)
        await settings.discover { _ in .missing }
        #expect(settings.configured.isEmpty)
        #expect(settings.status(.codex) == "Not installed")
        #expect(!settings.hasAgentLogin(.codex))
        #expect(settings.problem(.claudeCode) == "Not installed")
        await settings.discover { _ in .installed }
        #expect(settings.problem(.claudeCode) == nil)
        try settings.saveKey("key", for: .api(.openAI))
        #expect(settings.configured == [.api(.openAI)])
        #expect(!settings.configured.contains(.api(.ollama)))
        #expect(!settings.configured.contains(.api(.lmStudio)))
    }

    @Test("A Codex warning before the status line does not hide a working ChatGPT login")
    func leadingWarning() async throws {
        let folder = TestFolder()
        let file = try folder.executable(
            "codex",
            """
            #!/bin/sh
            printf 'warning\\nLogged in using ChatGPT\\r\\n' >&2
            """)
        #expect(await ProviderSettings.presence(of: .codex, executable: file) == .signedIn)
    }

    @Test("A CLI error cannot establish a sign-out, even after it printed a status")
    func failedStatus() async throws {
        let folder = TestFolder()
        let file = try folder.executable(
            "codex",
            """
            #!/bin/sh
            echo 'Logged in using ChatGPT' >&2
            exit 2
            """)
        #expect(await ProviderSettings.presence(of: .codex, executable: file) == .unknown)
        #expect(await ProviderSettings.presence(of: .claudeCode, executable: file) == .unknown)
    }

    @Test("Saving a key on the suggested port configures only that preset and leaves cleanup off")
    func setupOneServer() throws {
        let fixture = ProviderFixture()
        try fixture.providers.saveKey("fixture", for: .api(.ollama))
        let next = fixture.reopen()
        #expect(next.configured == [.api(.ollama)])
        #expect(!next.cleanup.enabled)
    }

    @Test("An initial unsuccessful setup does not permanently add a missing agent")
    func missingSetup() async {
        let fixture = ProviderFixture()
        let settings = fixture.providers
        await #expect(throws: CodexError.self) {
            try await settings.load(.codex) { throw CodexError.missing }
        }
        await settings.discover { _ in .missing }
        #expect(!settings.configured.contains(.codex))
        #expect(settings.problem(.codex) == "Not installed")
    }

    @Test("An inconclusive login check keeps the last verified account and list")
    func inconclusive() async throws {
        let fixture = ProviderFixture()
        let settings = fixture.providers
        let folder = TestFolder()
        let missingExecutable = folder.url.appending(path: "unavailable")
        let result = await ProviderSettings.presence(of: .codex, executable: missingExecutable)
        let model = ProviderModel(id: "one", name: "One")
        try await settings.load(.codex) { [model] }
        let choice = ModelSelection(connection: .codex, modelID: model.id)
        try #require(settings.select(choice))
        await settings.discover { item in item == .codex ? result : .missing }
        #expect(settings.catalogs[.codex] == [model])
        #expect(settings.hasAgentLogin(.codex) && settings.canUse(choice))
        #expect(settings.problem(.codex) == nil)
    }

    @Test("Removing an agent hides its old model list until the next successful account check")
    func uninstalled() async throws {
        let store = ProviderFixture()
        let settings = store.providers
        let model = ProviderModel(id: "fast", name: "Fast")
        try await settings.load(.antigravity) { [model] }
        await settings.discover { _ in .missing }
        #expect(!settings.configured.contains(.antigravity))
        #expect(settings.status(.antigravity) == "Not installed")
        try await settings.load(.antigravity) { [model] }
        #expect(settings.status(.antigravity) == "Signed in")
    }

    @Test("Disconnect hides auto-discovery until the user explicitly checks the agent again")
    func disconnect() async throws {
        let fixture = ProviderFixture()
        let settings = fixture.providers
        await settings.discover { _ in .signedIn }
        settings.disconnect(.codex)
        let reopened = fixture.reopen()
        await reopened.discover { _ in .signedIn }
        #expect(!reopened.configured.contains(.codex))
        try await reopened.load(.codex) { [.init(id: "one", name: "One")] }
        #expect(reopened.configured.contains(.codex))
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

    @Test(
        "Codex needs a ChatGPT login, even if a different type of login succeeds",
        arguments: ["Logged in using API key", "Logged in using ChatGPT", "Unrecognized account"])
    func loginType(_ response: String) async throws {
        let folder = TestFolder()
        let executable = try folder.executable(
            "codex",
            """
            #!/bin/sh
            [ "$1 $2" = "login status" ] || exit 1
            echo "\(response)" >&2
            """)
        let presence = await ProviderSettings.presence(of: .codex, executable: executable)
        #expect(presence == (response == "Logged in using ChatGPT" ? .signedIn : .installed))
    }

    @Test("A paused CLI model needs evidence of sign-in after relaunch")
    func pausedLogin() async throws {
        let store = ProviderFixture()
        let settings = store.providers
        let choice = ModelSelection(connection: .codex, modelID: "one")
        try await settings.load(.codex) { [.init(id: choice.modelID, name: "One")] }
        try #require(settings.select(choice))
        settings.assistant.pause()
        let reopened = store.reopen()
        let saved = try #require(reopened.assistant.pausedSelection)
        #expect(saved == choice)
        #expect(!reopened.select(saved))
        await reopened.discover { _ in .unknown }
        #expect(!reopened.canUse(saved))
        await reopened.discover { _ in .installed }
        #expect(!reopened.select(saved) && !reopened.assistant.isOn)
        await reopened.discover { $0 == .codex ? .signedIn : .missing }
        #expect(reopened.select(saved) && reopened.assistant.selection == choice)
    }

    @Test("A later failed login check hides stale models without picking a different assistant")
    func staleLogin() async throws {
        let store = ProviderFixture()
        let settings = store.providers
        try await settings.load(.codex) { [.init(id: "one", name: "One")] }
        let choice = ModelSelection(connection: .codex, modelID: "one")
        try #require(settings.select(choice))
        await settings.discover { _ in .installed }
        #expect(settings.status(.codex) == "Sign in again")
        #expect(!settings.hasAgentLogin(.codex))
        #expect(settings.assistantOptions(.codex).isEmpty)
        #expect(settings.assistant.selection == choice)
        try await settings.load(.codex) { [.init(id: "one", name: "One")] }
        #expect(settings.assistantOptions(.codex) == [choice])
    }
}
