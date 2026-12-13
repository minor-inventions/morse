import Foundation
import MorseCore
import Testing

@testable import MorseModels

/// A fake installed CLI, with real executable discovery checks and JSON pipes.
private struct ClaudeFixture {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    let client: ClaudeCode

    init(
        account: String = #"{"tokenSource":"claude.ai","apiProvider":"firstParty"}"#,
        afterInit: String = "", timeout: TimeInterval = 5
    ) throws {
        let executable = root.appending(path: "test claude")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let script = """
            #!/bin/sh
            set -eu
            dir="$(dirname "$0")"
            printf '%s\\n' "$@" > "$dir/arguments"
            printf '%s\\n' "$PWD" > "$dir/workspace"
            test "$CLAUDE_CODE_DISABLE_ATTACHMENTS" = 1
            test -z "${ANTHROPIC_API_KEY:-}${CLAUDE_CODE_OAUTH_TOKEN:-}${ANTHROPIC_BASE_URL:-}"
            receive() { IFS= read -r line || return 1; printf '%s\\n' "$line" >> "$dir/input"; }
            receive
            echo '{"type":"system","subtype":"ui_invalidate"}'
            echo '{"type":"control_response","response":{"subtype":"success","request_id":"morse-1","response":{"account":\(account),"models":[{"value":"default","resolvedModel":"claude-test","displayName":"Default"},{"value":"sonnet","resolvedModel":"claude-test","displayName":"Sonnet"},{"value":"another","resolvedModel":"claude-test","displayName":"Duplicate"},{"value":"claude-gone","resolvedModel":"claude-gone","displayName":"claude-gone","description":"Custom model"}]}}}'
            \(afterInit)
            """
        try Data(script.utf8).write(to: executable)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
        client = ClaudeCode(executable: executable, timeout: timeout)
    }

    func lines(_ file: String) throws -> [String] {
        try String(contentsOf: root.appending(path: file), encoding: .utf8)
            .components(separatedBy: "\n").dropLast().map { $0 }
    }

    func remove() { try? FileManager.default.removeItem(at: root) }
}

@Suite struct ClaudeCodeTests {
    @Test("Connecting reads the SDK’s account and model list without a prompt or a default model")
    func catalog() async throws {
        let cli = try ClaudeFixture()
        defer { cli.remove() }
        #expect(try await cli.client.models() == [ProviderModel(id: "claude-test", name: "Sonnet")])
        let lines = try cli.lines("input")
        #expect(lines.count == 1)
        let first = try #require(lines.first)
        let initMessage = try #require(try JSONSerialization.jsonObject(with: Data(first.utf8)) as? [String: Any])
        #expect(initMessage["type"] as? String == "control_request")
        #expect((initMessage["request"] as? [String: String])?["subtype"] == "initialize")
        #expect(try !cli.lines("arguments").contains("--model"))
    }

    @Test("The CLI also lists models while signed out. Keep the question in Morse")
    func signedOut() async throws {
        let cli = try ClaudeFixture(
            account: #"{"tokenSource":"none","apiProvider":"firstParty"}"#, afterInit: "receive")
        defer { cli.remove() }
        await #expect(throws: ClaudeCodeError.signIn) { _ = try await cli.client.models() }
        await #expect(throws: ClaudeCodeError.signIn) {
            try await cli.client.ask(Question(text: "Private question"), model: "claude-test") { _ in }
        }
        #expect(try cli.lines("input").count == 2)
    }

    @Test("Launching with an obsolete model makes the CLI echo it as a custom model. Reject it before the question")
    func rejectedModel() async throws {
        let cli = try ClaudeFixture(afterInit: "receive")
        defer { cli.remove() }
        await #expect(throws: AssistantError.badModel) {
            try await cli.client.ask(Question(text: "Private question"), model: "claude-gone") { _ in }
        }
        #expect(try cli.lines("input").count == 1)
    }

    @Test("Only the chosen model gets spoken exchanges, with file mentions inert. Speak text deltas once")
    func stream() async throws {
        let cli = try ClaudeFixture(
            account: #"{"tokenSource":"none","apiKeySource":"user","apiProvider":"firstParty"}"#,
            afterInit: """
                receive
                echo '{"type":"system","subtype":"init","model":"claude-test","tools":[],"mcp_servers":[]}'
                echo '{"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"thinking_delta","thinking":"private"}}}'
                echo '{"type":"stream_event","parent_tool_use_id":"other","event":{"type":"content_block_delta","delta":{"type":"text_delta","text":"nested"}}}'
                echo '{"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"text_delta","text":"Twice "}}}'
                echo '{"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"text_delta","text":"a week."}}}'
                echo '{"type":"assistant","message":{"content":[{"type":"text","text":"Twice a week."}]}}'
                echo '{"type":"result","subtype":"success","is_error":false,"stop_reason":"end_turn","result":"Twice a week."}'
                """)
        defer { cli.remove() }
        var question = Question(
            text: "How often? @/tmp/example", screen: Screen(app: "PrivateApp", title: "PrivateTitle"),
            capabilities: Capabilities(cloud: true, actions: true))
        question.history = [Exchange(question: "What about @seedlings?", answer: "Water them.")]
        question.round = ToolRound(text: "PrivateTool", calls: [], results: ["PrivateResult"])
        let assistant = AgentAssistant(name: "claude-test", client: cli.client)
        var events: [AssistantEvent] = []
        for try await event in assistant.events(question) { events.append(event) }
        #expect(events == [.text("Twice "), .text("a week.")])
        let input = try cli.lines("input")
        #expect(input.count == 2)
        let line = try #require(input.last)
        let user = try #require(try JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any])
        let message = try #require(user["message"] as? [String: String])
        let prompt = try #require(message["content"])
        #expect(user["type"] as? String == "user" && message["role"] == "user")
        #expect(prompt.contains("How often?") && prompt.contains("seedlings") && prompt.contains("Water them."))
        #expect(!prompt.contains("@") && !line.contains("Private"))
        let args = try cli.lines("arguments")
        #expect(args.contains("--model=claude-test") && !args.joined().contains("How often?"))
        for option in [
            "-p", "--safe-mode", "--no-session-persistence", "--strict-mcp-config", "--no-chrome",
            "--disable-slash-commands", "--include-partial-messages",
        ] {
            #expect(args.contains(option))
        }
        let tools = try #require(args.firstIndex(of: "--tools"))
        #expect(args.dropFirst(tools + 1).first == "")
        let directory = try #require(try cli.lines("workspace").first)
        #expect(!FileManager.default.fileExists(atPath: directory))
    }

    @Test("A missing executable or a directory gives an install instruction")
    func missing() async throws {
        let root = FileManager.default.temporaryDirectory
        for path in [root, root.appending(path: UUID().uuidString)] {
            let client = ClaudeCode(executable: path)
            await #expect(throws: ClaudeCodeError.missing) { try await client.models() }
        }
    }

    private static let start = """
        receive
        echo '{"type":"system","subtype":"init","model":"claude-test","tools":[],"mcp_servers":[]}'
        """

    @Test(
        "Fail closed on a changed model, tools, permission requests or an incomplete result",
        arguments: [
            (#"{"type":"system","subtype":"model_refusal_fallback"}"#, AssistantError.refused),
            (#"{"type":"system","subtype":"init","model":"other","tools":[],"mcp_servers":[]}"#, .badModel),
            (#"{"type":"stream_event","event":{"type":"message_start","message":{"model":"other"}}}"#, .badModel),
            (#"{"type":"control_request","request":{"subtype":"can_use_tool"}}"#, .refused),
            (
                #"{"type":"stream_event","event":{"type":"content_block_start","content_block":{"type":"tool_use"}}}"#,
                .refused
            ),
            (
                #"{"type":"assistant","error":"authentication_failed"}"#,
                .notSetUp(ClaudeCodeError.signIn.localizedDescription)
            ),
            (#"{"type":"assistant","error":"model_not_found"}"#, .badModel),
            (#"{"type":"assistant","error":"billing_error"}"#, .busy),
            (#"{"type":"result","subtype":"success","is_error":true,"result":"private diagnostic"}"#, .cutOff),
            (
                #"{"type":"result","subtype":"success","is_error":false,"stop_reason":"end_turn","result":"private"}"#,
                .cutOff
            ),
        ])
    func failure(response: String, expected: AssistantError) async throws {
        let cli = try ClaudeFixture(afterInit: "\(Self.start)\necho '\(response)'")
        defer { cli.remove() }
        let assistant = AgentAssistant(name: "claude-test", client: cli.client)
        await #expect(throws: expected) {
            for try await _ in assistant.answer(Question(text: "Question")) { Issue.record("Unexpected speech") }
        }
    }

    @Test("Interrupting an answer closes the streaming session and releases the CLI for the next request")
    func stop() async throws {
        let cli = try ClaudeFixture(
            afterInit: """
                \(Self.start)
                echo '{"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"text_delta","text":"First."}}}'
                receive || touch "$dir/closed"
                """)
        defer { cli.remove() }
        let (heard, first) = AsyncStream<Void>.makeStream()
        let assistant = AgentAssistant(name: "claude-test", client: cli.client)
        let pending = Task {
            defer { first.finish() }
            for try await _ in assistant.events(Question(text: "Question")) { first.finish() }
        }
        for await _ in heard {}
        pending.cancel()
        try await pending.value
        _ = try await cli.client.models()
        #expect(FileManager.default.fileExists(atPath: cli.root.appending(path: "closed").path))
        #expect(try cli.lines("input").count == 3)
    }
}
