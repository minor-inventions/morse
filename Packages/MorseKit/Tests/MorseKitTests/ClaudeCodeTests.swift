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
        models: String = """
        [{"value":"default","resolvedModel":"claude-test","displayName":"Default"},
         {"value":"sonnet","resolvedModel":"claude-test","displayName":"Sonnet"},
         {"value":"another","resolvedModel":"claude-test","displayName":"Duplicate"}]
        """,
        policy: String = #"{"allDisabled":true,"policyHookCount":0}"#, servers: String = "[]",
        selection: String = #""subtype":"success","response":{"model":"claude-test"}"#,
        startup: String? = nil, answer: String = "", timeout: TimeInterval = 5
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
        try Data(script.utf8).write(to: executable)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
        client = ClaudeCode(executable: executable, timeout: timeout)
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

    func remove() { try? FileManager.default.removeItem(at: root) }
}

@Suite(.serialized) struct ClaudeCodeTests {
    @Test("Connecting reads the SDK’s account and model list without a prompt or a default model")
    func catalog() async throws {
        let cli = try ClaudeFixture()
        defer { cli.remove() }
        #expect(try await cli.client.models() == [ProviderModel(id: "claude-test", name: "Sonnet")])
        #expect(try cli.lines("input").count == 3)
        #expect(try cli.requests().compactMap { $0["subtype"] } == ["initialize", "get_hooks_listing", "mcp_status"])
        #expect(try !cli.lines("arguments").contains { $0.hasPrefix("--model") })
    }

    @Test("Only pinned IDs are selectable, including the sole default and curated gateway models")
    func restrictedCatalogs() async throws {
        let only = try ClaudeFixture(
            models: #"[{"value":"default","resolvedModel":"claude-test","displayName":"Default"}]"#)
        defer { only.remove() }
        #expect(try await only.client.models().map(\.id) == ["claude-test"])
        let cli = try ClaudeFixture(
            account: #"{"apiProvider":"bedrock","tokenSource":"none"}"#,
            models: """
                [{"value":"a","resolvedModel":"a","displayName":" One "},
                 {"value":"b","resolvedModel":"b","displayName":"One"},
                 {"value":"c","resolvedModel":" ","displayName":"Blank"},
                 {"value":"d","resolvedModel":"e ","displayName":"Untrimmed"}]
                """)
        defer { cli.remove() }
        #expect(
            try await cli.client.models() == [
                ProviderModel(id: "a", name: "One"), ProviderModel(id: "b", name: "One (b)"),
            ])
    }

    @Test("A CLI without pinned model IDs needs an update")
    func incompatible() async throws {
        let cli = try ClaudeFixture(models: #"[{"value":"sonnet","displayName":"Sonnet"}]"#)
        defer { cli.remove() }
        await #expect(throws: ClaudeCodeError.incompatible) { _ = try await cli.client.models() }
    }

    @Test(
        "A startup outage keeps the model, a revoked login asks for sign-in, and settings errors stay private",
        arguments: [
            ("org_config_required_unavailable", AssistantError.unreachable),
            ("org_config_refused", .notSetUp(ClaudeCodeError.signIn.localizedDescription)),
            ("gateway_signin_required", .notSetUp(ClaudeCodeError.signIn.localizedDescription)),
            ("provider_not_allowed", .notSetUp(ClaudeCodeError.configuration.localizedDescription)),
            ("cli_version_too_old", .notSetUp(ClaudeCodeError.incompatible.localizedDescription)),
            ("config_file_invalid", .notSetUp(ClaudeCodeError.configuration.localizedDescription)),
        ])
    func startup(reason: String, expected: AssistantError) async throws {
        let cli = try ClaudeFixture(startup: reason)
        defer { cli.remove() }
        let assistant = AgentAssistant(name: "claude-test", client: cli.client)
        await #expect(throws: expected) {
            for try await _ in assistant.answer(Question(text: "Private question")) {
                Issue.record("Unexpected speech")
            }
        }
        #expect(try cli.lines("input").count == 1)
    }

    @Test(
        "Managed hooks, an unknown policy or an active tool server stop Ask before any conversation",
        arguments: [
            (#"{"allDisabled":true,"policyHookCount":1}"#, "[]"),
            (#"{"allDisabled":true,"policyHookCount":0,"policyUnreadable":true}"#, "[]"),
            (#"{"allDisabled":false,"policyHookCount":0}"#, "[]"),
            ("{}", "[]"),
            (#"{"allDisabled":true,"policyHookCount":0}"#, #"[{"name":"server"}]"#),
        ])
    func customizations(policy: String, servers: String) async throws {
        let cli = try ClaudeFixture(policy: policy, servers: servers)
        defer { cli.remove() }
        await #expect(throws: ClaudeCodeError.customizations) {
            try await cli.client.ask("Private question", model: "claude-test") { _ in }
        }
        #expect(try !cli.lines("input").joined().contains("Private question"))
    }

    @Test("The CLI also lists models while signed out. Keep the question in Morse")
    func signedOut() async throws {
        let cli = try ClaudeFixture(account: #"{"tokenSource":"none","apiProvider":"firstParty"}"#)
        defer { cli.remove() }
        await #expect(throws: ClaudeCodeError.signIn) { _ = try await cli.client.models() }
        await #expect(throws: ClaudeCodeError.signIn) {
            try await cli.client.ask("Private question", model: "claude-test") { _ in }
        }
        #expect(try cli.lines("input").count == 2)
    }

    @Test(
        "A retired, changed or rejected model keeps the question in Morse",
        arguments: [
            ("claude-gone", #""subtype":"success","response":{"model":"claude-gone"}"#, AssistantError.badModel),
            ("claude-test", #""subtype":"success","response":{"model":"other"}"#, .badModel),
            ("claude-test", #""subtype":"error","error_code":"restricted_by_org","model":"other""#, .badModel),
            ("claude-test", #""subtype":"error","error_code":"check_unreachable","model":"other""#, .unreachable),
            ("claude-test", #""subtype":"error","error_code":"check_server_error""#, .unreachable),
            ("claude-test", #""subtype":"error","error_code":"rate_limit""#, .busy),
            ("claude-test", #""subtype":"error","error_code":"credits_required""#, .busy),
            (
                "claude-test", #""subtype":"error","error_code":"auth_failed""#,
                .notSetUp(ClaudeCodeError.signIn.localizedDescription)
            ),
        ])
    func rejectedModel(model: String, reply: String, expected: AssistantError) async throws {
        let cli = try ClaudeFixture(selection: reply)
        defer { cli.remove() }
        let assistant = AgentAssistant(name: model, client: cli.client)
        await #expect(throws: expected) {
            for try await _ in assistant.answer(Question(text: "Private question")) {
                Issue.record("Unexpected speech")
            }
        }
        #expect(try cli.lines("input").count == (model == "claude-gone" ? 3 : 4))
    }

    @Test("Only the chosen model gets spoken exchanges, with file mentions inert. Speak text deltas once")
    func stream() async throws {
        let cli = try ClaudeFixture(
            account: #"{"tokenSource":"none","apiKeySource":"user","apiProvider":"firstParty"}"#,
            answer: """
                \(Self.start)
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
        #expect(input.count == 5)
        #expect(try cli.requests().last == ["subtype": "set_model", "model": "sonnet"])
        let line = try #require(input.last)
        let user = try #require(try JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any])
        let message = try #require(user["message"] as? [String: String])
        let prompt = try #require(message["content"])
        #expect(user["type"] as? String == "user" && message["role"] == "user")
        #expect(prompt.contains("How often?") && prompt.contains("seedlings") && prompt.contains("Water them."))
        #expect(!prompt.contains("@") && !line.contains("Private"))
        let args = try cli.lines("arguments")
        #expect(!args.contains { $0.hasPrefix("--model") } && !args.joined().contains("How often?"))
        for option in [
            "-p", "--safe-mode", "--no-session-persistence", "--strict-mcp-config", "--no-chrome",
            "--disable-slash-commands", "--include-partial-messages", "--fallback-model=",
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

    @Test("A reviewed task sends only the approved brief, file and references with no live file mentions")
    func codingTask() async throws {
        let project = try SampleProject("@MainActor let pickup = 12")
        defer { project.close() }
        let proposal = #"{"summary":"Pickup is free","edits":[{"before":"pickup = 12","after":"pickup = 0"}]}"#
        let frame = try JSONSerialization.data(
            withJSONObject: [
                "type": "stream_event",
                "event": ["type": "content_block_delta", "delta": ["type": "text_delta", "text": proposal]],
            ] as [String: Any])
        let cli = try ClaudeFixture(
            answer: """
                \(Self.start)
                printf '%s\\n' '\(String(decoding: frame, as: UTF8.self))'
                echo '{"type":"result","subtype":"success","is_error":false,"stop_reason":"end_turn"}'
                """)
        defer { cli.remove() }
        let source = try project.source
        let task = try CodingRequest(brief: "Fix pickup @station", source: source, notes: "Keep express.")
        let change = try await cli.client.propose(task, model: "claude-test")
        #expect(change.updated == "@MainActor let pickup = 0")
        #expect(try project.source.contents == source.contents)
        let line = try #require(try cli.lines("input").last)
        let request = try #require(try JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any])
        let prompt = try #require((request["message"] as? [String: String])?["content"])
        #expect(!prompt.contains("@") && !prompt.contains(project.root.path))
        let sent = try #require(try JSONSerialization.jsonObject(with: Data(prompt.utf8)) as? [String: Any])
        #expect((sent["source"] as? [String: String])?["contents"] == source.contents)
        #expect(sent["notes"] as? String == "Keep express.")
        #expect(sent["brief"] as? String == "Fix pickup @station")
        #expect(try cli.lines("arguments").contains("--safe-mode"))
        #expect(try !cli.lines("workspace").contains(project.root.path))
    }

    @Test("A changed context file stops a coding task before any source leaves the Mac")
    func changedReference() async throws {
        let project = try SampleProject()
        defer { project.close() }
        let url = project.root.appending(path: "CheckoutTests.swift")
        try Data("let fee = 0".utf8).write(to: url)
        let task = try CodingRequest(
            brief: "Fix pickup", source: project.source, references: [CodingSource(project: project.root, file: url)])
        try Data("a later change".utf8).write(to: url)
        let cli = try ClaudeFixture()
        defer { cli.remove() }
        await #expect(throws: CodingError.stale) { _ = try await cli.client.propose(task, model: "claude-test") }
        #expect(try cli.lines("input").count == 4)
    }

    private static let start = """
        echo '{"type":"system","subtype":"init","model":"claude-test","tools":[],"mcp_servers":[]}'
        """

    @Test(
        "Fail closed on a changed model, tools, permission requests or an incomplete result",
        arguments: [
            (#"{"type":"system","subtype":"model_refusal_fallback"}"#, AssistantError.refused),
            (#"{"type":"system","subtype":"model_fallback"}"#, .badModel),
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
        let cli = try ClaudeFixture(answer: "\(Self.start)\necho '\(response)'\nreceive")
        defer { cli.remove() }
        let assistant = AgentAssistant(name: "claude-test", client: cli.client)
        await #expect(throws: expected) {
            for try await _ in assistant.answer(Question(text: "Question")) { Issue.record("Unexpected speech") }
        }
        #expect(try !cli.requests().contains { $0["subtype"] == "interrupt" })
    }

    @Test("Never speak a delta received before Claude Code confirms tools are off")
    func prematureSpeech() async throws {
        let cli = try ClaudeFixture(
            answer: """
                echo '{"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"text_delta","text":"Early"}}}'
                """)
        defer { cli.remove() }
        await #expect(throws: AssistantError.cutOff) {
            try await cli.client.ask("Test", model: "claude-test") { _ in Issue.record("Unexpected speech") }
        }
    }

    @Test("A timeout interrupts Claude Code before closing the pipe")
    func timeout() async throws {
        let cli = try ClaudeFixture(answer: "\(Self.start)\nreceive", timeout: 1)
        defer { cli.remove() }
        await #expect(throws: AssistantError.timeout) {
            try await cli.client.ask("Test", model: "claude-test") { _ in }
        }
        #expect(try cli.requests().last?["subtype"] == "interrupt")
    }

    @Test("Interrupting an answer closes the streaming session and releases the CLI for the next request")
    func stop() async throws {
        let cli = try ClaudeFixture(
            answer: """
                \(Self.start)
                echo '{"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"text_delta","text":"First."}}}'
                receive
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
        #expect(try cli.requests().contains { $0["subtype"] == "interrupt" })
        #expect(FileManager.default.fileExists(atPath: cli.root.appending(path: "closed").path))
        #expect(try cli.lines("input").count == 9)
    }
}
