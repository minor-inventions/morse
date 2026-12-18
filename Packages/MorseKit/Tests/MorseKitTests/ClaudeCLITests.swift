import Foundation
import MorseDo
import Testing

@testable import MorseModels

/// A fake executable with real process launch and JSON pipes.
private struct ClaudeFixture {
    let root: URL
    let client: ClaudeCLI

    init(
        _ scratch: TestFolder, account: String = #"{"tokenSource":"claude.ai","apiProvider":"firstParty"}"#,
        models: String = """
        [{"value":"default","resolvedModel":"claude-test","displayName":"Default"},
         {"value":"sonnet","resolvedModel":"claude-test","displayName":"Sonnet"},
         {"value":"another","resolvedModel":"claude-test","displayName":"Duplicate"}]
        """,
        policy: String = #"{"allDisabled":true,"policyHookCount":0}"#, servers: String = "[]",
        selection: String = #""subtype":"success","response":{"model":"claude-test"}"#,
        startup: String? = nil, answer: String = "", timeout: TimeInterval = 5
    ) throws {
        let script = """
            #!/bin/sh
            set -eu
            dir="$(dirname "$0")"
            printf '%s\\n' "$@" > "$dir/arguments"
            printf '%s\\n' "$PWD" >> "$dir/workspace"
            test "$CLAUDE_CODE_DISABLE_AGENT_VIEW" = 1
            test "$CLAUDE_CODE_DISABLE_BACKGROUND_TASKS" = 1
            test "$CLAUDE_CODE_SKIP_PROMPT_HISTORY" = 1
            test "$CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC" = 1
            test "$CLAUDE_CODE_DISABLE_ATTACHMENTS" = 1
            test -z "${CLAUDE_CONFIG_DIR:-}${CLAUDE_PLUGIN_ROOT:-}${OTEL_EXPORTER_OTLP_ENDPOINT:-}"
            test "$TMPDIR" -ef "$PWD"
            test "$CLAUDE_CODE_STARTUP_FAILURE_RESULTS" = 1
            test -z "${ANTHROPIC_API_KEY:-}${CLAUDE_CODE_OAUTH_TOKEN:-}${ANTHROPIC_BASE_URL:-}"
            receive() { IFS= read -r line || return 1; printf '%s\\n' "$line" >> "$dir/input"; }
            receive
            if [ -n "\(startup ?? "")" ]; then
                echo '{"type":"result","is_error":true,"startup_failure_reason":"\(startup ?? "")","errors":["secret"]}'
                exit 1
            fi
            echo '{"type":"system","subtype":"ui_invalidate"}'
            echo '{"type":"keep_alive"}'
            echo '{"type":"control_response","response":{"subtype":"success","request_id":"initialize","response":{"account":\(account),"models":\(models.replacingOccurrences(of: "\n", with: ""))}}}'
            receive
            echo '{"type":"control_response","response":{"subtype":"success","request_id":"get_hooks_listing","response":{"policy":\(policy),"safeMode":{"managedHooksStillApply":true}}}}'
            receive
            echo '{"type":"control_response","response":{"subtype":"success","request_id":"mcp_status","response":{"mcpServers":\(servers)}}}'
            receive
            echo '{"type":"keep_alive"}'
            echo '{"type":"control_response","response":{"request_id":"set_model",\(selection)}}'
            receive
            \(answer)
            """
        let executable = try scratch.executable("\(UUID())/test claude", script)
        root = executable.deletingLastPathComponent()
        client = ClaudeCLI(executable: executable, home: scratch.url, timeout: timeout)
    }

    func lines(_ file: String) throws -> [String] {
        try String(contentsOf: root.appending(path: file), encoding: .utf8)
            .components(separatedBy: "\n").dropLast().map { $0 }
    }

    func requests() throws -> [[String: String]] {
        try lines("input").compactMap { line in
            let frame = try JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any]
            guard let request = frame?["request"] as? [String: String] else { return nil }
            #expect(frame?["type"] as? String == "control_request")
            #expect(frame?["request_id"] as? String == request["subtype"])
            return request
        }
    }
}

@Suite(.serialized) struct ClaudeCLITests {
    private let scratch = TestFolder()

    @Test("Connecting reads the CLI’s account and model list without a prompt or a default model")
    func catalog() async throws {
        let cli = try ClaudeFixture(scratch)
        #expect(
            try await cli.client.models() == [
                ProviderModel(id: "claude-test", name: "Sonnet", operations: [.assistant])
            ])
        #expect(try cli.lines("input").count == 3)
        #expect(try cli.requests().compactMap { $0["subtype"] } == ["initialize", "get_hooks_listing", "mcp_status"])
        #expect(try !cli.lines("arguments").contains { $0.hasPrefix("--model") })
    }

    @Test("Changing the CLI’s billing source after discovery stops before any user content")
    func changedAccount() async throws {
        let cli = try ClaudeFixture(scratch)
        _ = try await cli.client.models()
        let executable = cli.client.executable
        let script = try String(contentsOf: executable, encoding: .utf8)
        try script.replacingOccurrences(of: #""tokenSource":"claude.ai""#, with: #""apiKeySource":"helper""#)
            .write(to: executable, atomically: false, encoding: .utf8)
        await #expect(throws: AssistantError.self) {
            try await cli.client.plan(Self.turn, model: "claude-test") { _ in Issue.record("Unexpected reply") }
        }
        #expect(try !cli.lines("input").joined().contains("synthetic"))
    }

    @Test(
        "Reject signed-out accounts, unknown hook policy, managed hooks, MCP and changed models before the task",
        arguments: ["signedOut", "unknown", "hook", "mcp", "model", "startup", "missingModel"])
    func preflight(_ problem: String) async throws {
        let cli = try ClaudeFixture(
            scratch,
            account: problem == "signedOut" ? #"{"tokenSource":"none"}"# : #"{"tokenSource":"claude.ai"}"#,
            policy: problem == "unknown"
                ? "{}" : #"{"allDisabled":true,"policyHookCount":\#(problem == "hook" ? 1 : 0)}"#,
            servers: problem == "mcp" ? "[{}]" : "[]",
            selection: #""subtype":"success","response":{"model":"\#(problem == "model" ? "other" : "claude-test")"}"#,
            startup: problem == "startup" ? "provider_not_allowed" : nil)
        await #expect(throws: AssistantError.self) {
            try await cli.client.plan(Self.turn, model: problem == "missingModel" ? "removed" : "claude-test") { _ in
                Issue.record("Unexpected reply")
            }
        }
        let frames = try cli.lines("input")
        #expect(!frames.isEmpty)
        #expect(!frames.joined().contains("synthetic"))
        #expect(!frames.joined().contains("AQID"))
    }

    private static let start = """
        echo '{"type":"system","subtype":"init","model":"claude-test","tools":[],"mcp_servers":[],"plugins":[],"skills":[]}'
        """

    private static let turn = PlannerTurn(
        instructions: "Fixed grammar", text: "W76 synthetic @/tmp/marker", frame: Data([1, 2, 3]),
        corrections: ["First change demo@example.invalid", "Second change"])

    @Test("Chat, Guide and Drive reach Morse’s command reader in order with no duplicate final message")
    func stream() async throws {
        let cli = try ClaudeFixture(
            scratch,
            answer: #"""
                \#(Self.start)
                printf '%s\n' '{"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"text_delta","text":"say \"Hello\"\npoi"}}}'
                printf '%s\n' '{"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"text_delta","text":"nt #2\npress #3\ndone"}}}'
                echo '{"type":"assistant","message":{"content":[{"type":"text","text":"duplicate"}]}}'
                echo '{"type":"result","subtype":"success","is_error":false,"stop_reason":"end_turn"}'
                """#)
        let planner = ClaudeCLIPlanner(client: cli.client, model: "claude-test")
        var reader = CommandStream()
        var commands: [PlannedLine] = []
        var chunks = 0
        for try await piece in planner.plan(Self.turn) {
            commands += reader.feed(piece)
            chunks += 1
        }
        #expect(chunks == 2)
        #expect(
            commands == [
                .command(.say("Hello"), line: #"say "Hello""#),
                .command(.show(GuideMark(.point, .control(2))), line: "point #2"),
                .command(.pressControl(3), line: "press #3"),
            ])
        #expect(reader.finish() == [.command(.done(nil), line: "done")])
        let args = try cli.lines("arguments")
        #expect(!args.joined().contains("synthetic"))
        #expect(args.contains("--no-session-persistence"))
        #expect(args.contains("--safe-mode"))
        #expect(args.contains("--strict-mcp-config"))
        #expect(!args.contains("--remote-control"))
        #expect(!args.contains("--resume"))
        for (flag, value) in [
            ("--tools", ""), ("--permission-prompts", "none"), ("--setting-sources", ""),
            ("--max-turns", "1"), ("--system-prompt-snapshot", "off"),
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
        #expect(
            blocks.compactMap { $0["text"] as? String } == [
                "W76 synthetic ＠/tmp/marker", "First change demo@example.invalid", "Second change",
            ])
        #expect(
            blocks.compactMap { $0["source"] as? [String: String] } == [
                ["type": "base64", "media_type": "image/jpeg", "data": "AQID"]
            ])
        let path = try #require(cli.lines("workspace").first)
        #expect(!FileManager.default.fileExists(atPath: path))
    }
    @Test(
        "Fail closed on a changed model, tools, permission requests or an incomplete result",
        arguments: [
            (#"{"type":"system","subtype":"model_refusal_fallback"}"#, AssistantError.refused),
            (#"{"type":"system","subtype":"model_fallback"}"#, .badModel),
            (
                #"{"type":"system","subtype":"init","model":"claude-test","tools":[],"mcp_servers":[],"plugins":[{}],"skills":[]}"#,
                .refused
            ),
            (
                #"{"type":"system","subtype":"init","model":"claude-test","tools":[],"mcp_servers":[],"plugins":[],"skills":["x"]}"#,
                .refused
            ),
            (#"{"type":"assistant","message":{"content":[{"type":"tool_use"}]}}"#, .refused),
            (#"{"type":"assistant","parent_tool_use_id":"child"}"#, .refused),
            ("not-json", .cutOff),
            (#"{"type":"system","subtype":"init","model":"claude-test","tools":["Read"],"mcp_servers":[]}"#, .refused),
            (#"{"type":"system","subtype":"init","model":"claude-test","tools":[],"mcp_servers":[{}]}"#, .refused),
            (#"{"type":"result","stop_reason":"refusal"}"#, .refused),
            (#"{"type":"stream_event","event":{"content_block":{"type":"server_tool_use"}}}"#, .refused),
            (#"{"type":"stream_event","event":{"content_block":{"type":"mcp_tool_use"}}}"#, .refused),
            (#"{"type":"system","subtype":"init","model":"other","tools":[],"mcp_servers":[]}"#, .badModel),
            (#"{"type":"stream_event","event":{"type":"message_start","message":{"model":"other"}}}"#, .badModel),
            (#"{"type":"control_request","request":{"subtype":"can_use_tool"}}"#, .refused),
            (
                #"{"type":"stream_event","event":{"type":"content_block_start","content_block":{"type":"tool_use"}}}"#,
                .refused
            ),
            (
                #"{"type":"assistant","error":"authentication_failed"}"#,
                .notSetUp("Check your Claude Code sign-in in Terminal.")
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
        let cli = try ClaudeFixture(scratch, answer: "\(Self.start)\necho '\(response)'\nreceive")
        let planner = ClaudeCLIPlanner(client: cli.client, model: "claude-test")
        await #expect(throws: expected) {
            for try await _ in planner.plan(Self.turn) { Issue.record("Unexpected planner text") }
        }
        #expect(try !cli.requests().contains { $0["subtype"] == "interrupt" })
    }

    @Test("Morse dry-runs the CLI’s lines and stops on a refused control")
    func dryRun() async throws {
        let cli = try ClaudeFixture(
            scratch,
            answer: #"""
                \#(Self.start)
                printf '%s\n' '{"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"text_delta","text":"say \"Hello\"\npoint #2\npress #2\npress #9\npress return\n"}}}'
                echo '{"type":"result","subtype":"success","is_error":false,"stop_reason":"end_turn"}'
                """#)
        let events = Events()
        let run = AgentRun(
            task: "Synthetic W76", planner: ClaudeCLIPlanner(client: cli.client, model: "claude-test"),
            observer: FixedObserver(), executor: DryRunExecutor(), quick: false)
        #expect(try await run.run(events.add) == .outOfTurns)
        #expect(events.all.contains(#"ran say "Hello" → would show: Hello"#))
        #expect(events.all.contains { $0.hasPrefix("ran point #2 → would point") })
        #expect(events.all.contains { $0.hasPrefix("ran press #2 → would AXPress") })
        #expect(events.all.contains("refused press #9: there's no control #9"))
        #expect(!events.all.contains { $0.hasPrefix("ran press return") })
    }

    @Test("Never forward a delta received before Claude Code confirms tools are off")
    func prematureSpeech() async throws {
        let cli = try ClaudeFixture(
            scratch,
            answer: """
                echo '{"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"text_delta","text":"Early"}}}'
                """)
        await #expect(throws: AssistantError.cutOff) {
            try await cli.client.plan(Self.turn, model: "claude-test") { _ in Issue.record("Unexpected text") }
        }
    }

    @Test("A timeout interrupts Claude Code before closing the pipe")
    func timeout() async throws {
        let cli = try ClaudeFixture(scratch, answer: "\(Self.start)\nreceive", timeout: 1)
        await #expect(throws: AssistantError.timeout) {
            try await cli.client.plan(Self.turn, model: "claude-test") { _ in }
        }
        #expect(try cli.requests().last?["subtype"] == "interrupt")
    }

    @Test("Interrupting an answer closes the streaming session and releases the CLI for the next request")
    func stop() async throws {
        let cli = try ClaudeFixture(
            scratch,
            answer: """
                \(Self.start)
                echo '{"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"text_delta","text":"First."}}}'
                receive
                receive || touch "$dir/closed"
                """)
        let (heard, first) = AsyncStream<Void>.makeStream()
        let planner = ClaudeCLIPlanner(client: cli.client, model: "claude-test")
        let pending = Task {
            defer { first.finish() }
            for try await _ in planner.plan(Self.turn) { first.finish() }
        }
        for await _ in heard {}
        pending.cancel()
        try await pending.value
        _ = try await cli.client.models()
        #expect(try cli.requests().contains { $0["subtype"] == "interrupt" })
        #expect(FileManager.default.fileExists(atPath: cli.root.appending(path: "closed").path))
        #expect(try cli.lines("input").count == 9)
        let workspaces = try cli.lines("workspace")
        #expect(Set(workspaces).count == 2)
        #expect(workspaces.allSatisfy { !FileManager.default.fileExists(atPath: $0) })
    }
}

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
        settings.assistant.attach(cli.client)
        try await settings.load(.claudeCLI)
        #expect(settings.assistant.selection == api)
        #expect(fixture.reopen().assistant.selection == api)
        #expect(!settings.quickItems.contains(.claudeCLI))
        #expect(fixture.keys.accounts == accounts)
    }

    @Test("An injected CLI needs its own catalog and explicit selection. A normal build cannot use it")
    func selection() async throws {
        let fixture = ProviderFixture()
        fixture.defaults.set("claudeCode", forKey: "assistantBrain")
        let settings = fixture.providers
        let item = ProviderItem.claudeCLI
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
        settings.assistant.attach(cli.client)
        #expect(settings.all.contains(item))
        #expect(!settings.select(choice))
        #expect(settings.keyAccount(for: item) == nil)
        #expect(item != .api(.anthropic))
        #expect(!item.supportsModel(.cleanup) && !item.supportsModel(.decisions))
        try await settings.load(.claudeCLI)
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
    }
}
