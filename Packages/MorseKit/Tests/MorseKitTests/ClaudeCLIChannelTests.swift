import Foundation
import MorseCore
import MorseShell
import Testing

@testable import MorseModels

@Suite(.serialized) @MainActor struct ClaudeCLIChannelTests {
    @Test("The same download can offer Claude Code on Beta and remove it on Stable")
    func channels() {
        let stable = "https://example.invalid/stable.xml"
        let beta = "https://example.invalid/beta.xml"
        let configured = UpdateFeed(url: stable, betaURL: beta, publicKey: "synthetic")
        for feed in [
            configured, UpdateFeed(url: stable, publicKey: "synthetic"),
            UpdateFeed(url: nil, betaURL: beta, publicKey: nil),
        ] {
            for joined in [true, false] {
                let status = UpdateStatus(
                    feed: feed, shortVersion: "0.4.0", build: "286.1", beta: joined, leftBetaAt: "286.1")
                let enabled = status.offersClaudeCode(launch: .installed, debug: false, testing: false)
                #expect(enabled == (feed == configured && joined))
                #expect(!status.offersClaudeCode(launch: .installed, debug: false, testing: true))
                #expect(!status.offersClaudeCode(launch: .standalone, debug: false, testing: false))
                #expect(status.offersClaudeCode(launch: .standalone, debug: true, testing: false))
                #expect(!status.offersClaudeCode(launch: .standalone, debug: true, testing: true))
                for launch in [AppLaunch.companion, .refused, .snapshot, .installed] {
                    #expect(!status.offersClaudeCode(launch: launch, debug: true, testing: false))
                }
            }
        }
    }

    @Test("Leaving Beta interrupts a blocked stream and invalidates retained planners, models and reviews")
    func leave() async throws {
        let scratch = TestFolder()
        defer { _ = scratch }
        let cli = try ClaudeFixture(
            scratch,
            answer: """
                echo '{"type":"system","subtype":"init","model":"claude-test","tools":[],"skills":[],"mcp_servers":[]}'
                echo '{"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"text_delta","text":"Hi"}}}'
                receive
                receive || touch "$dir/closed"
                """)
        try cli.install(in: scratch)
        let fixture = ProviderFixture()
        let settings = fixture.providers
        let assistant = settings.assistant
        assistant.offerInstalledClaudeCode(home: scratch.url, systemRoot: scratch.url, environment: [:])
        #expect(!cli.launched)
        try await settings.load(.claudeCLI)
        let choice = try #require(settings.assistantOptions(.claudeCLI).first)
        let credentials = settings.credentialRevision
        try #require(settings.select(choice))
        let planner = try assistant.makePlanner()
        var iterator = planner.plan(ClaudeCLITests.turn).makeAsyncIterator()
        try #require(try await iterator.next() == "Hi")
        settings.setClaudeCodeAvailable(false)
        #expect(!assistant.isOn)
        #expect(assistant.selection == nil)
        #expect(!settings.all.contains(.claudeCLI))
        #expect(settings.claudeSignInMethod == nil)
        #expect(!settings.select(choice))
        #expect(settings.credentialRevision != credentials)
        await assistant.stopClaudeCode()
        #expect(FileManager.default.fileExists(atPath: cli.root.appending(path: "closed").path))
        #expect(try cli.lines("workspace").allSatisfy { !FileManager.default.fileExists(atPath: $0) })
        await #expect(throws: CancellationError.self) {
            for try await _ in planner.plan(ClaudeCLITests.turn) { Issue.record("Unexpected reply") }
        }
        let reopened = fixture.reopen()
        #expect(!reopened.assistant.isOn)
        #expect(!reopened.all.contains(.claudeCLI))
        assistant.offerInstalledClaudeCode(home: scratch.url, systemRoot: scratch.url, environment: [:])
        #expect(!settings.select(choice))
        #expect(try cli.lines("workspace").count == 2)
        try await settings.load(.claudeCLI)
        #expect(!assistant.isOn)
        #expect(settings.select(choice))
        #expect(try cli.userFrames().count == 1)
    }

    @Test("A catalog from an earlier Beta session cannot complete after rejoining or switch an API user")
    func stale() async throws {
        let scratch = TestFolder()
        defer { _ = scratch }
        let cli = try ClaudeFixture(scratch)
        try cli.install(in: scratch)
        let fixture = ProviderFixture()
        let settings = fixture.providers
        let assistant = settings.assistant
        try settings.saveKey("synthetic", for: .api(.anthropic))
        let api = try #require(settings.assistantOptions(.api(.anthropic)).first)
        try #require(settings.select(api))
        assistant.offerInstalledClaudeCode(home: scratch.url, systemRoot: scratch.url, environment: [:])
        await #expect(throws: CancellationError.self) {
            try await settings.load(.claudeCLI) {
                settings.setClaudeCodeAvailable(false)
                assistant.offerInstalledClaudeCode(home: scratch.url, systemRoot: scratch.url, environment: [:])
                return [ProviderModel(id: "stale", name: "Stale")]
            }
        }
        #expect(!settings.hasCatalog(.claudeCLI, for: .assistant))
        #expect(assistant.selection == api)
        #expect(!cli.launched)
    }
}
