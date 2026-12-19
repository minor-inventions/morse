import Foundation
import MorseDo
import Synchronization
import Testing

@testable import MorseModels

@Suite(.serialized) struct ClaudeCLITests {
    private let scratch = TestFolder()

    private static let start = """
        echo '{"type":"system","subtype":"init","session_id":"synthetic-session","model":"claude-test","tools":[],"mcp_servers":[],"plugins":[],"skills":[]}'
        """

    static let turn = PlannerTurn(
        instructions: "Fixed grammar", text: "W76 synthetic @/tmp/marker", frame: Data([1, 2, 3]),
        corrections: ["First change demo@example.invalid", "Second change"])

    @Test("One foreground task shares a process across observations and releases it before another task")
    func taskBoundary() async throws {
        let cli = try ClaudeFixture(
            scratch,
            answer: #"""
                \#(Self.start)
                for reply in first second; do
                    printf '%s\n' '{"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"text_delta","text":"'"$reply"'"}}}'
                    echo '{"type":"result","subtype":"success","is_error":false,"stop_reason":"end_turn"}'
                    receive || exit 0
                done
                """#)
        _ = try await cli.client.models()
        let planner = ClaudeCLIPlanner(client: cli.client, model: "claude-test")
        #expect(await planner.warm() == nil)
        let prior = "PRIOR_CHAT_e257949c"
        let active: any Planner = planner
        for task in 0..<2 {
            let request = active.task("CURRENT_\(task)", withHistory: "\(prior) CURRENT_\(task)")
            let session = planner.openSession()
            var replies = [String]()
            for look in 0..<2 {
                var turn = Self.turn
                turn.text = "\(request) OBSERVATION_\(look)"
                turn.corrections = look == 0 ? [] : ["CORRECTION_\(task)"]
                for try await piece in session.plan(turn) { replies.append(piece) }
            }
            await session.close()
            await #expect(throws: CancellationError.self) {
                for try await _ in session.plan(Self.turn) { Issue.record("Closed task reused") }
            }
            #expect(replies == ["first", "second"])
            #expect(try cli.lines("workspace").allSatisfy { !FileManager.default.fileExists(atPath: $0) })
        }
        let frames = try cli.userFrames()
        #expect(frames.count == 4)
        for (index, frame) in frames.enumerated() {
            let task = index / 2
            #expect(!frame.contains(prior))
            #expect(frame.contains("CURRENT_\(task)"))
            #expect(!frame.contains("CURRENT_\(1 - task)"))
            #expect(frame.contains("OBSERVATION_\(index % 2)"))
            #expect(frame.contains("CORRECTION_\(task)") == (index % 2 == 1))
            #expect(!frame.contains("CORRECTION_\(1 - task)"))
        }
        #expect(try Set(cli.lines("workspace")).count == 3)
        #expect(try cli.requests().filter { $0["subtype"] == "set_model" }.count == 2)
    }

    @Test("Distinct text blocks cannot join into a different control number")
    func textBlocks() async throws {
        let cli = try ClaudeFixture(
            scratch,
            answer: #"""
                \#(Self.start)
                echo '{"type":"stream_event","event":{"type":"content_block_start","index":0,"content_block":{"type":"text"}}}'
                echo '{"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"text_delta","text":"press #1"}}}'
                echo '{"type":"stream_event","event":{"type":"content_block_start","index":1,"content_block":{"type":"text"}}}'
                echo '{"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"text_delta","text":"2"}}}'
                echo '{"type":"result","subtype":"success","is_error":false,"stop_reason":"end_turn"}'
                """#)
        _ = try await cli.client.models()
        let planner = ClaudeCLIPlanner(client: cli.client, model: "claude-test")
        var reply = ""
        for try await piece in planner.plan(Self.turn) { reply += piece }
        #expect(reply == "press #1\n2")
    }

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
        _ = try await cli.client.models()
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
                #"{"type":"system","subtype":"init","model":"claude-test","tools":[],"mcp_servers":[],"plugins":[{}],"skills":[],"plugin_errors":[{}]}"#,
                .refused
            ),
            (
                #"{"type":"system","subtype":"init","model":"claude-test","tools":[],"mcp_servers":[],"plugins":[],"skills":["x"]}"#,
                .refused
            ),
            (#"{"type":"assistant","message":{"content":[{"type":"tool_use"}]}}"#, .refused),
            (#"{"type":"assistant","parent_tool_use_id":"child"}"#, .refused),
            (#"{"type":"assistant","message":{"model":"other","content":[]}}"#, .badModel),
            (
                #"{"type":"stream_event","event":{"type":"message_delta","delta":{"stop_reason":"max_tokens"}}}"#,
                .cutOff
            ),
            (#"{"type":"stream_event","event":{"type":"message_delta","delta":{"stop_reason":"refusal"}}}"#, .refused),
            ("not-json", .cutOff),
            (#"{"type":"stream_event","session_id":"another","event":{}}"#, .refused),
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
        _ = try await cli.client.models()
        let planner = ClaudeCLIPlanner(client: cli.client, model: "claude-test")
        await #expect(throws: expected) {
            for try await _ in planner.plan(Self.turn) { Issue.record("Unexpected planner text") }
        }
        #expect(try !cli.requests().contains { $0["subtype"] == "interrupt" })
    }

    @Test("Morse dry-runs two observations in one CLI task")
    func observations() async throws {
        let cli = try ClaudeFixture(
            scratch,
            answer: #"""
                \#(Self.start)
                printf '%s\n' '{"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"text_delta","text":"say \"Hello\""}}}'
                echo '{"type":"result","subtype":"success","is_error":false,"stop_reason":"end_turn"}'
                receive
                echo '{"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"text_delta","text":"done"}}}'
                echo '{"type":"result","subtype":"success","is_error":false,"stop_reason":"end_turn"}'
                """#)
        _ = try await cli.client.models()
        let events = Events()
        let run = AgentRun(
            task: "Synthetic W76", planner: ClaudeCLIPlanner(client: cli.client, model: "claude-test"),
            observer: FixedObserver(), executor: DryRunExecutor(), turns: 2, quick: false)
        #expect(try await run.run(events.add) == .done(nil))
        #expect(events.all.contains("observed 2"))
        #expect(try cli.lines("workspace").count == 2)
        #expect(try cli.requests().filter { $0["subtype"] == "set_model" }.count == 1)
        #expect(try cli.lines("workspace").allSatisfy { !FileManager.default.fileExists(atPath: $0) })
    }

    @Test("Morse dry-runs a fresh look after refusing a streamed step without replaying the rest")
    func interruptedStep() async throws {
        let cli = try ClaudeFixture(
            scratch,
            answer: #"""
                \#(Self.start)
                if [ ! -f "$dir/refused" ]; then
                    touch "$dir/refused"
                    printf '%s\n' '{"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"text_delta","text":"press #9\npress return\n"}}}'
                    receive
                else
                    echo '{"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"text_delta","text":"done"}}}'
                    echo '{"type":"result","subtype":"success","is_error":false,"stop_reason":"end_turn"}'
                fi
                """#)
        _ = try await cli.client.models()
        let events = Events()
        let run = AgentRun(
            task: "Synthetic W76", planner: ClaudeCLIPlanner(client: cli.client, model: "claude-test"),
            observer: FixedObserver(), executor: DryRunExecutor(), turns: 2, quick: false)
        #expect(try await run.run(events.add) == .done(nil))
        #expect(events.all.contains("refused press #9: there's no control #9"))
        #expect(!events.all.contains { $0.hasPrefix("ran press return") })
        #expect(try cli.requests().contains { $0["subtype"] == "interrupt" })
        #expect(try cli.lines("workspace").count == 3)
    }

    @Test("A direct file lookup stays local with Claude Code selected")
    func localFile() async throws {
        let cli = try ClaudeFixture(scratch)
        _ = try await cli.client.models()
        let planner = ClaudeCLIPlanner(client: cli.client, model: "claude-test")
        let observer = FixedObserver()
        let queries = Mutex<[String]>([])
        let run = AgentRun(
            task: "Search my files for private marker", planner: planner, observer: observer,
            executor: DryRunExecutor(),
            showFiles: { request in queries.withLock { $0.append(request.text) } })
        #expect(try await run.run { _ in } == .done(nil))
        #expect(queries.withLock { $0 } == ["private marker"])
        #expect(observer.looks.withLock { $0 } == 0)
        #expect(try cli.lines("statusChecks").count == 1)
        #expect(try cli.lines("workspace").count == 1)
        #expect(try cli.userFrames().isEmpty)
    }

    @Test("Morse dry-runs no retry after a broken CLI stream")
    func broken() async throws {
        let cli = try ClaudeFixture(scratch, answer: "\(Self.start)\necho broken")
        _ = try await cli.client.models()
        let events = Events()
        let run = AgentRun(
            task: "Synthetic W76", planner: ClaudeCLIPlanner(client: cli.client, model: "claude-test"),
            observer: FixedObserver(), executor: DryRunExecutor(), turns: 2, quick: false)
        await #expect(throws: AssistantError.cutOff) { _ = try await run.run(events.add) }
        #expect(!events.all.contains("observed 2"))
        #expect(try cli.lines("workspace").count == 2)
        #expect(try cli.lines("workspace").allSatisfy { !FileManager.default.fileExists(atPath: $0) })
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
        _ = try await cli.client.models()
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
        _ = try await cli.client.models()
        await #expect(throws: AssistantError.cutOff) {
            try await cli.client.plan(Self.turn, model: "claude-test") { _ in Issue.record("Unexpected text") }
        }
    }

    @Test("A timeout interrupts Claude Code before closing the pipe")
    func timeout() async throws {
        let cli = try ClaudeFixture(scratch, answer: "\(Self.start)\nreceive", timeout: 1)
        _ = try await cli.client.models()
        await #expect(throws: AssistantError.timeout) {
            try await cli.client.plan(Self.turn, model: "claude-test") { _ in }
        }
        #expect(try cli.requests().last?["subtype"] == "interrupt")
    }

    @Test("Quitting waits for the interrupted CLI and its workspace, and refuses new discovery")
    func quit() async throws {
        let cli = try ClaudeFixture(
            scratch,
            answer: """
                \(Self.start)
                echo '{"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"text_delta","text":"First."}}}'
                receive
                receive || touch "$dir/closed"
                """)
        _ = try await cli.client.models()
        let session = ClaudeCLIPlanner(client: cli.client, model: "claude-test").openSession()
        var iterator = session.plan(Self.turn).makeAsyncIterator()
        try #require(try await iterator.next() == "First.")
        await cli.client.stop().value
        #expect(FileManager.default.fileExists(atPath: cli.root.appending(path: "closed").path))
        #expect(try cli.lines("workspace").allSatisfy { !FileManager.default.fileExists(atPath: $0) })
        await #expect(throws: CancellationError.self) { _ = try await cli.client.models() }
        #expect(try cli.lines("workspace").count == 2)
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
        _ = try await cli.client.models()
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
        #expect(try cli.lines("input").count == 12)
        let workspaces = try cli.lines("workspace")
        #expect(Set(workspaces).count == 3)
        #expect(workspaces.allSatisfy { !FileManager.default.fileExists(atPath: $0) })
    }
}
