import Foundation
import Testing

@testable import MorseDictation
@testable import MorseModels

@MainActor @Suite(.serialized) struct ClaudePolishTests {
    @Test(
        "Polish uses one text-only request and rejects unsafe changes",
        arguments: ["Don’t send 42 files.", "Send 42 files.", "Don’t send 43 files."])
    func polish(reply: String) async throws {
        let folder = TestFolder()
        defer { _ = folder }
        let cli = try ClaudeFixture(
            folder,
            answer: """
                echo '{"type":"system","subtype":"init","model":"claude-test","tools":[],"mcp_servers":[],"skills":[]}'
                echo '{"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"text_delta","text":"\(reply)"}}}'
                echo '{"type":"result","subtype":"success","is_error":false,"stop_reason":"end_turn"}'
                """)
        try cli.install(in: folder)
        let fixture = ProviderFixture()
        let settings = fixture.providers
        settings.assistant.offerInstalledClaudeCode(home: folder.url, systemRoot: folder.url, environment: [:])
        try await settings.load(.claudeCLI)
        #expect(settings.claudePolishModel == nil)
        let choice = try #require(settings.assistantOptions(.claudeCLI).first)
        try #require(settings.select(choice))
        let revision = settings.assistant.selectionRevision
        let original = "um don’t send 42 files"
        await #expect(throws: CleanupError.noModel) {
            try await settings.polishDictation(original, revision: revision - 1)
        }
        if reply == "Don’t send 42 files." {
            let result = try await settings.polishDictation(original, revision: revision)
            #expect(result == reply)
        } else {
            await #expect(throws: CleanupError.changedMeaning) {
                try await settings.polishDictation(original, revision: revision)
            }
        }
        let frames = try cli.userFrames()
        try #require(frames.count == 1)
        #expect(frames[0].contains(original))
        #expect(!frames[0].contains("image"))
        #expect(!settings.cleanup.enabled)
        settings.setClaudeCodeAvailable(false)
        #expect(settings.claudePolishModel == nil)
    }

    @Test("A configured API key cannot be used as Claude.ai history polish")
    func apiKey() async throws {
        let folder = TestFolder()
        defer { _ = folder }
        let cli = try ClaudeFixture(
            folder,
            account: #"{"apiProvider":"firstParty","apiKeySource":"ANTHROPIC_API_KEY"}"#,
            status: #"{"loggedIn":true,"authMethod":"api_key","apiProvider":"firstParty"}"#)
        try cli.install(in: folder)
        let fixture = ProviderFixture()
        let settings = fixture.providers
        settings.assistant.offerInstalledClaudeCode(home: folder.url, systemRoot: folder.url, environment: [:])
        try await settings.load(.claudeCLI)
        let choice = try #require(settings.assistantOptions(.claudeCLI).first)
        try #require(settings.select(choice))
        #expect(settings.claudePolishModel == nil)
        await #expect(throws: CleanupError.noModel) {
            try await settings.polishDictation("um hello", revision: settings.assistant.selectionRevision)
        }
        #expect(try cli.userFrames().isEmpty)
    }
}
