import Foundation
import Testing

@testable import MorseModels

@Suite(.serialized) struct ClaudeCLITests {
    private let scratch = TestFolder()

    static let initialFrame = """
        {"type":"system","subtype":"init","session_id":"synthetic-session","model":"claude-test","tools":[],"mcp_servers":[],"plugins":[],"skills":[]}
        """
    private static let start = "echo '\(initialFrame)'"
    static let text = "W76 synthetic @/tmp/marker demo@example.invalid"

    @Test("Plugin inventory permits text streaming without granting tools or duplicating the final message")
    func stream() async throws {
        let cli = try ClaudeFixture(
            scratch,
            answer: #"""
                echo '{"type":"system","subtype":"init","model":"claude-test","tools":[],"skills":[],"mcp_servers":[],"plugins":[{"name":"synthetic","path":"/synthetic/example"}]}'
                printf '%s\n' '{"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"text_delta","text":"First li"}}}'
                printf '%s\n' '{"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"text_delta","text":"ne\nsecond \"line\""}}}'
                echo '{"type":"assistant","message":{"content":[{"type":"text","text":"duplicate"}]}}'
                echo '{"type":"result","subtype":"success","is_error":false,"stop_reason":"end_turn"}'
                """#)
        _ = try await cli.client.models()
        #expect(try await cli.ask() == "First line\nsecond \"line\"")
        #expect(try cli.userFrames().count == 1)
        let args = try cli.lines("arguments")
        #expect(!args.joined().contains("synthetic"))
        #expect(args.contains("--no-session-persistence"))
        #expect(args.contains("--safe-mode"))
        #expect(args.contains("--strict-mcp-config"))
        #expect(!args.contains("--remote-control"))
        #expect(!args.contains("--resume"))
        #expect(!args.contains("--max-turns"))
        for (flag, value) in [
            ("--tools", ""), ("--permission-prompts", "none"), ("--setting-sources", "user"),
            ("--system-prompt-snapshot", "off"),
        ] {
            let index = try #require(args.firstIndex(of: flag))
            #expect(args.dropFirst(index + 1).first == value)
        }
        #expect(args.contains("--disable-slash-commands"))
        #expect(args.contains("--no-chrome"))
        #expect(!args.contains("--dangerously-skip-permissions"))
        let settings = try #require(args.first { $0.contains("disableAllHooks") })
        let flags = try JSONDecoder().decode([String: Bool].self, from: Data(settings.utf8))
        #expect(flags["disableAllHooks"] == true)
        #expect(flags["remoteControlAtStartup"] == false)
        #expect(flags["autoMemoryEnabled"] == false)
        #expect(flags["disableClaudeAiConnectors"] == true)
        #expect(try cli.requests().last?["model"] == "sonnet")
        let input = try #require(cli.lines("input").last)
        let json = try JSONSerialization.jsonObject(with: Data(input.utf8)) as? [String: Any]
        let message = try #require(json?["message"] as? [String: Any])
        let blocks = try #require(message["content"] as? [[String: Any]])
        #expect(blocks.count == 1)
        #expect(blocks.first?["text"] as? String == "W76 synthetic ＠/tmp/marker demo@example.invalid")
        let path = try #require(cli.lines("workspace").first)
        #expect(!FileManager.default.fileExists(atPath: path))
    }

    @Test("A refused tool call ends the live pipe without sending an interrupt")
    func refusedTool() async throws {
        let response = #"{"type":"control_request","request":{"subtype":"can_use_tool"}}"#
        let cli = try ClaudeFixture(scratch, answer: "\(Self.start)\necho '\(response)'\nreceive")
        _ = try await cli.client.models()
        await #expect(throws: AssistantError.refused) { try await cli.ask() }
        #expect(try !cli.requests().contains { $0["subtype"] == "interrupt" })
    }

    @Test("A broken reply fails without a retry or a leftover workspace")
    func broken() async throws {
        let cli = try ClaudeFixture(scratch, answer: "\(Self.start)\necho broken")
        _ = try await cli.client.models()
        await #expect(throws: AssistantError.cutOff) { try await cli.ask() }
        #expect(try cli.lines("workspace").count == 2)
        #expect(try cli.lines("workspace").allSatisfy { !FileManager.default.fileExists(atPath: $0) })
    }

    @Test("A timeout interrupts Claude Code before closing the pipe")
    func timeout() async throws {
        let cli = try ClaudeFixture(scratch, answer: "\(Self.start)\nreceive", timeout: 1)
        _ = try await cli.client.models()
        await #expect(throws: AssistantError.timeout) { try await cli.ask() }
        #expect(try cli.requests().last?["subtype"] == "interrupt")
    }

    /// Streams some text, then waits to be interrupted and closed.
    private static let streaming = """
        \(start)
        echo '{"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"text_delta","text":"First."}}}'
        touch "$dir/streaming"
        receive
        receive || touch "$dir/closed"
        """

    @Test("Quitting waits for the interrupted CLI and its workspace, and refuses new discovery")
    func quit() async throws {
        let cli = try ClaudeFixture(scratch, answer: Self.streaming)
        _ = try await cli.client.models()
        let pending = Task { try await cli.ask() }
        try await cli.waitUntilStreaming()
        await cli.client.stop().value
        await #expect(throws: CancellationError.self) { try await pending.value }
        #expect(FileManager.default.fileExists(atPath: cli.root.appending(path: "closed").path))
        #expect(try cli.lines("workspace").allSatisfy { !FileManager.default.fileExists(atPath: $0) })
        await #expect(throws: CancellationError.self) { _ = try await cli.client.models() }
        #expect(try cli.lines("workspace").count == 2)
    }

    @Test("Cancelling a reply closes its session and releases the CLI for the next request")
    func stop() async throws {
        let cli = try ClaudeFixture(scratch, answer: Self.streaming)
        _ = try await cli.client.models()
        let pending = Task { try await cli.ask() }
        try await cli.waitUntilStreaming()
        pending.cancel()
        await #expect(throws: CancellationError.self) { try await pending.value }
        _ = try await cli.client.models()
        #expect(try cli.requests().contains { $0["subtype"] == "interrupt" })
        #expect(FileManager.default.fileExists(atPath: cli.root.appending(path: "closed").path))
        #expect(try cli.lines("input").count == 12)
        let workspaces = try cli.lines("workspace")
        #expect(Set(workspaces).count == 3)
        #expect(workspaces.allSatisfy { !FileManager.default.fileExists(atPath: $0) })
    }
}
