import Foundation
import Testing

@testable import MorseModels

extension ClaudeCLI {
    func plan(_ turn: PlannerTurn, model: String, receive: @Sendable (String) -> Void) async throws {
        for try await piece in ClaudeCLIPlanner(client: self, model: model).plan(turn) { receive(piece) }
    }
}

/// A fake executable with real process launch and JSON pipes.
struct ClaudeFixture {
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
        startup: String? = nil, answer: String = "", timeout: TimeInterval = 5,
        environment: [String: String] = [:], check: String = "",
        status: String = #"{"loggedIn":true,"authMethod":"claude.ai","apiProvider":"firstParty"}"#,
        exit: Int = 0
    ) throws {
        let script = """
            #!/bin/sh
            set -eu
            dir="$(dirname "$0")"
            test "$CLAUDE_CODE_SAFE_MODE" = 1
            test "$CLAUDE_CODE_DISABLE_AGENT_VIEW" = 1
            test "$MORSE_AGENT_RUN" = 1
            test "$CLAUDE_CODE_DISABLE_BACKGROUND_TASKS" = 1
            test "$CLAUDE_CODE_SKIP_PROMPT_HISTORY" = 1
            test "$CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC" = 1
            test "$CLAUDE_CODE_DISABLE_ATTACHMENTS" = 1
            test -z "${CLAUDE_CODE_USE_POWERSHELL_TOOL:-}${CLAUDE_PLUGIN_ROOT:-}${OTEL_EXPORTER_OTLP_ENDPOINT:-}${CLAUDE_CODE_SESSION_ID:-}"
            test -z "${CLAUDECODE:-}${CLAUDE_CODE_MESSAGING_SOCKET:-}${UNRELATED_SECRET:-}"
            test "$TMPDIR" -ef "$PWD"
            test "$CLAUDE_CODE_STARTUP_FAILURE_RESULTS" = 1
            \(check)
            if [ "$1" = auth ]; then
                test "$#" = 2 && test "$2" = status || exit 7
                if IFS= read -r line; then exit 8; fi
                printf '%s\\n' "$PWD" >> "$dir/statusChecks"
                if [ -f "$dir/newStatus" ]; then cat "$dir/newStatus"; else printf '%s' '\(status)'; fi
                exit \(exit)
            fi
            printf '%s\\n' "$@" > "$dir/arguments"
            printf '%s\\n' "$PWD" >> "$dir/workspace"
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
        let executable = try scratch.executable("\(UUID())/test cli/claude", script)
        root = executable.deletingLastPathComponent()
        client = try ClaudeCLI(executable: executable, home: scratch.url, timeout: timeout, environment: environment)
    }

    func lines(_ file: String) throws -> [String] {
        try String(contentsOf: root.appending(path: file), encoding: .utf8)
            .components(separatedBy: "\n").dropLast().map { $0 }
    }

    func userFrames() throws -> [String] {
        guard FileManager.default.fileExists(atPath: root.appending(path: "input").path) else { return [] }
        return try lines("input").filter {
            let frame = try JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any]
            return frame?["type"] as? String == "user"
        }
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

@Suite(.serialized) struct ClaudeCLIConnectionTests {
    private let scratch = TestFolder()

    @Test("Only a specific executable can be attached and replacement requires a new connection")
    func executable() async throws {
        let file = try scratch.write("cli/claude")
        #expect(throws: AssistantError.self) { try ClaudeCLI(executable: file, home: scratch.url, environment: [:]) }
        let cli = try ClaudeFixture(scratch)
        _ = try await cli.client.models()
        try FileManager.default.moveItem(at: cli.client.executable, to: cli.root.appending(path: "original"))
        let replacement = try scratch.executable(
            "replacement/claude", "#!/bin/sh\ntouch \"$(dirname \"$0\")/replaced\"")
        try FileManager.default.moveItem(
            at: replacement, to: cli.client.executable)
        await #expect(throws: AssistantError.self) { _ = try await cli.client.models() }
        #expect(!FileManager.default.fileExists(atPath: cli.root.appending(path: "replaced").path))
    }

    @Test("Never drop a host provider lock and continue on another route")
    func managedHost() throws {
        #expect(throws: AssistantError.self) {
            try ClaudeFixture(scratch, environment: ["CLAUDE_CODE_PROVIDER_MANAGED_BY_HOST": "1"])
        }
    }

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

    @Test("Keep Claude’s chosen cloud profile, custom config, API and client certificate settings private to the child")
    func launchContext() async throws {
        let cli = try ClaudeFixture(
            scratch, account: #"{"apiProvider":"bedrock"}"#,
            environment: [
                "CLAUDE_CONFIG_DIR": "/synthetic/profile", "CLAUDE_CODE_USE_BEDROCK": "1",
                "AWS_PROFILE": "synthetic", "CLAUDE_CODE_CLIENT_CERT": "/synthetic/cert",
                "ANTHROPIC_API_KEY": "synthetic", "ANTHROPIC_BASE_URL": "https://synthetic.invalid",
                "CLAUDE_CODE_SESSION_ID": "parent", "CLAUDECODE": "1", "CLAUDE_CODE_MESSAGING_SOCKET": "parent",
                "CLAUDE_CODE_USE_POWERSHELL_TOOL": "1", "CLAUDE_PLUGIN_ROOT": "plugin",
                "OTEL_EXPORTER_OTLP_ENDPOINT": "private", "UNRELATED_SECRET": "private",
            ],
            check: """
                test "$CLAUDE_CONFIG_DIR" = /synthetic/profile
                test "$CLAUDE_CODE_USE_BEDROCK" = 1
                test "$AWS_PROFILE" = synthetic
                test "$CLAUDE_CODE_CLIENT_CERT" = /synthetic/cert
                test "$ANTHROPIC_API_KEY" = synthetic
                test "$ANTHROPIC_BASE_URL" = https://synthetic.invalid
                """, status: #"{"loggedIn":true,"authMethod":"third_party","apiProvider":"bedrock"}"#)
        #expect(try await cli.client.models().count == 1)
        #expect(cli.client.signInMethod == "Amazon Bedrock")
        #expect(try !cli.lines("arguments").joined().contains("synthetic"))
    }

    @Test("Never send task content before discovery of the CLI account")
    func unreviewed() async throws {
        let cli = try ClaudeFixture(scratch)
        await #expect(throws: AssistantError.self) {
            try await cli.client.plan(ClaudeCLITests.turn, model: "claude-test") { _ in Issue.record("Unexpected reply")
            }
        }
        #expect(!FileManager.default.fileExists(atPath: cli.root.appending(path: "input").path))
    }

    @Test(
        "Reject a first launch that disagrees with the configured destination",
        arguments: [
            ["CLAUDE_CODE_USE_MANTLE": "1"], ["CLAUDE_CODE_USE_ANTHROPIC_AWS": "1"],
            ["CLAUDE_CODE_USE_ANTHROPIC_GOOGLE_CLOUD": "1"], ["CLAUDE_CODE_OAUTH_TOKEN": "synthetic"],
            ["ANTHROPIC_AUTH_TOKEN": "synthetic"], ["CLAUDE_CODE_USE_VERTEX": "1"], ["CLAUDE_CODE_USE_FOUNDRY": "true"],
            ["ANTHROPIC_API_KEY": "synthetic"],
            ["CLAUDE_CODE_USE_BEDROCK": "1"], ["CLAUDE_CODE_USE_BEDROCK": "1", "CLAUDE_CODE_USE_VERTEX": "1"],
        ])
    func routeMismatch(environment: [String: String]) async throws {
        let cli = try ClaudeFixture(scratch, environment: environment)
        await #expect(throws: AssistantError.self) { _ = try await cli.client.models() }
        #expect(try cli.userFrames().isEmpty)
    }

    @Test(
        "Use the CLI’s reported sign-in method without identifying an account or promising a plan",
        arguments: [
            ("claude.ai", "claude.ai", "none", "Claude.ai"),
            ("oauth_token", "CLAUDE_CODE_OAUTH_TOKEN", "none", "OAuth token"),
            ("api_key", "none", "ANTHROPIC_API_KEY", "API key"),
            ("api_key", "none", "/login managed key", "API key"),
            ("api_key_helper", "none", "apiKeyHelper", "API key helper"),
        ])
    func method(method: String, token: String, key: String, label: String) async throws {
        let cli = try ClaudeFixture(
            scratch,
            account: #"{"apiProvider":"firstParty","tokenSource":"\#(token)","apiKeySource":"\#(key)"}"#,
            status: """
                {
                    "loggedIn":true,"authMethod":"\(method)","apiProvider":"firstParty","email":"private"
                }
                """)
        #expect(cli.client.signInMethod == nil)
        _ = try await cli.client.models()
        #expect(cli.client.signInMethod == label)
        #expect(try cli.lines("statusChecks") == cli.lines("workspace"))
    }

    @Test(
        "Third-party sign-in must agree with the provider on the task connection",
        arguments: [
            ("vertex", "Google Vertex AI"), ("foundry", "Microsoft Foundry"), ("gateway", "Enterprise gateway"),
        ])
    func cloud(provider: String, label: String) async throws {
        let cli = try ClaudeFixture(
            scratch, account: #"{"apiProvider":"\#(provider)"}"#,
            status: #"{"loggedIn":true,"authMethod":"third_party","apiProvider":"\#(provider)"}"#)
        _ = try await cli.client.models()
        #expect(cli.client.signInMethod == label)
    }

    @Test("A status document above the byte limit fails even if the JSON is valid")
    func oversized() async throws {
        let cli = try ClaudeFixture(scratch)
        let json = #"{"loggedIn":true,"authMethod":"claude.ai","apiProvider":"firstParty"}"#
        try Data((json + String(repeating: " ", count: 65536)).utf8).write(to: cli.root.appending(path: "newStatus"))
        await #expect(throws: AssistantError.cutOff) { _ = try await cli.client.models() }
        #expect(try cli.userFrames().isEmpty)
        #expect(cli.client.signInMethod == nil)
    }

    @Test("Keep a saved sign-in alongside a key when Claude Code reports that key as active")
    func coexistence() async throws {
        let cli = try ClaudeFixture(
            scratch,
            account: #"{"apiProvider":"firstParty","tokenSource":"claude.ai","apiKeySource":"ANTHROPIC_API_KEY"}"#,
            answer: """
                echo '{"type":"system","subtype":"init","model":"claude-test","tools":[],"mcp_servers":[],"plugins":[],"skills":[]}'
                echo '{"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"text_delta","text":"done"}}}'
                echo '{"type":"result","subtype":"success","is_error":false,"stop_reason":"end_turn"}'
                """,
            environment: ["ANTHROPIC_API_KEY": "synthetic"],
            check: #"test "$ANTHROPIC_API_KEY" = synthetic"#,
            status: #"{"loggedIn":true,"authMethod":"api_key","apiProvider":"firstParty"}"#)
        _ = try await cli.client.models()
        #expect(cli.client.signInMethod == "API key")
        try await cli.client.plan(ClaudeCLITests.turn, model: "claude-test") { _ in }
        #expect(try cli.lines("statusChecks").count == 2)
        let frames = try cli.userFrames()
        #expect(frames.count == 1)
        #expect(frames.first?.contains("W76 synthetic") == true)
        #expect(frames.first?.contains("AQID") == true)
    }

    @Test(
        "Unresolved destination cannot label or send a single task frame",
        arguments: [
            ("unrecognized", "none", "claude.ai"),
            ("claude.ai", "ANTHROPIC_API_KEY", "claude.ai"),
            ("claude.ai", "unknown", "api_key"),
            ("claude.ai", "none", "api_key"),
            ("none", "ANTHROPIC_API_KEY", "claude.ai"),
            ("claude.ai", "none", "third_party"),
        ])
    func unresolved(token: String, key: String, method: String) async throws {
        let cli = try ClaudeFixture(
            scratch,
            account: #"{"apiProvider":"firstParty","tokenSource":"\#(token)","apiKeySource":"\#(key)"}"#,
            status: #"{"loggedIn":true,"authMethod":"\#(method)","apiProvider":"firstParty"}"#)
        await #expect(throws: AssistantError.self) { _ = try await cli.client.models() }
        #expect(cli.client.signInMethod == nil)
        await #expect(throws: AssistantError.self) {
            try await cli.client.plan(ClaudeCLITests.turn, model: "claude-test") { _ in }
        }
        #expect(try cli.userFrames().isEmpty)
    }

    @Test(
        "Status must complete successfully before starting a session",
        arguments: [
            ("not JSON", 0), ("{}", 0),
            (#"{"loggedIn":false,"authMethod":"claude.ai","apiProvider":"firstParty"}"#, 0),
            (#"{"loggedIn":true,"authMethod":"other","apiProvider":"firstParty"}"#, 0),
            (#"{"loggedIn":true,"authMethod":"claude.ai","apiProvider":"firstParty"}"#, 1),
        ])
    func unusableStatus(status: String, exit: Int) async throws {
        let cli = try ClaudeFixture(scratch, status: status, exit: exit)
        await #expect(throws: AssistantError.self) { _ = try await cli.client.models() }
        #expect(!FileManager.default.fileExists(atPath: cli.root.appending(path: "input").path))
        #expect(cli.client.signInMethod == nil)
    }

    @Test(
        "Recheck the reported method and identity before sending a prompt or JPEG",
        arguments: [
            #"{"loggedIn":true,"authMethod":"api_key","apiProvider":"firstParty"}"#,
            #"{"loggedIn":true,"authMethod":"third_party","apiProvider":"bedrock"}"#,
            #"{"loggedIn":true,"authMethod":"claude.ai","apiProvider":"firstParty","orgId":"changed"}"#,
            #"{"loggedIn":false,"authMethod":"none","apiProvider":"firstParty"}"#,
        ])
    func changedStatus(status: String) async throws {
        let cli = try ClaudeFixture(scratch)
        _ = try await cli.client.models()
        try Data(status.utf8).write(to: cli.root.appending(path: "newStatus"))
        await #expect(throws: AssistantError.self) {
            try await cli.client.plan(ClaudeCLITests.turn, model: "claude-test") { _ in }
        }
        #expect(try cli.userFrames().isEmpty)
        #expect(try cli.lines("statusChecks").count == 2)
    }

    @Test("Changing sign-in between screen observations keeps the second text and image out of the pipe")
    func changedDuringTask() async throws {
        let cli = try ClaudeFixture(
            scratch,
            answer: """
                echo '{"type":"system","subtype":"init","model":"claude-test","tools":[],"mcp_servers":[],"plugins":[],"skills":[]}'
                echo '{"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"text_delta","text":"first"}}}'
                echo '{"type":"result","subtype":"success","is_error":false,"stop_reason":"end_turn"}'
                receive
                """)
        _ = try await cli.client.models()
        let session = ClaudeCLIPlanner(client: cli.client, model: "claude-test").openSession()
        for try await piece in session.plan(ClaudeCLITests.turn) { #expect(piece == "first") }
        let status =
            #"{"loggedIn":true,"authMethod":"claude.ai","apiProvider":"firstParty","configDirectory":"changed"}"#
        try Data(status.utf8).write(to: cli.root.appending(path: "newStatus"))
        let second = PlannerTurn(instructions: "Fixed grammar", text: "second", frame: Data([4, 5, 6]))
        await #expect(throws: AssistantError.self) {
            for try await _ in session.plan(second) { Issue.record("Unexpected reply") }
        }
        await session.close()
        #expect(try cli.lines("statusChecks").count == 3)
        #expect(try cli.userFrames().count == 1)
        #expect(try cli.lines("workspace").allSatisfy { !FileManager.default.fileExists(atPath: $0) })
    }

    @Test("Malformed session metadata cannot masquerade as a missing key")
    func malformed() async throws {
        let cli = try ClaudeFixture(
            scratch, account: #"{"apiProvider":"firstParty","tokenSource":"claude.ai","apiKeySource":true}"#)
        await #expect(throws: AssistantError.self) { _ = try await cli.client.models() }
        #expect(cli.client.signInMethod == nil)
        #expect(try cli.userFrames().isEmpty)
    }

    @Test("Changing the CLI’s sign-in after discovery stops before any user content")
    func changedAccount() async throws {
        let cli = try ClaudeFixture(
            scratch, account: #"'"$account"'"#,
            check: """
                account='{"apiProvider":"firstParty","tokenSource":"claude.ai"}'
                if [ -f "$dir/changed" ]; then account='{"apiProvider":"firstParty","apiKeySource":"helper"}'; fi
                """)
        _ = try await cli.client.models()
        try Data().write(to: cli.root.appending(path: "changed"))
        await #expect(throws: AssistantError.self) {
            try await cli.client.plan(ClaudeCLITests.turn, model: "claude-test") { _ in Issue.record("Unexpected reply")
            }
        }
        #expect(try cli.userFrames().isEmpty)
    }

    @Test(
        "Reject signed-out accounts, unknown hook policy, managed hooks, MCP and changed models before the task",
        arguments: ["signedOut", "unknown", "hook", "mcp", "model", "startup", "missingModel"])
    func preflight(_ problem: String) async throws {
        let cli = try ClaudeFixture(
            scratch,
            account: problem == "signedOut"
                ? #"{"apiProvider":"firstParty","tokenSource":"none"}"#
                : #"{"apiProvider":"firstParty","tokenSource":"claude.ai"}"#,
            policy: problem == "unknown"
                ? "{}" : #"{"allDisabled":true,"policyHookCount":\#(problem == "hook" ? 1 : 0)}"#,
            servers: problem == "mcp" ? "[{}]" : "[]",
            selection: #""subtype":"success","response":{"model":"\#(problem == "model" ? "other" : "claude-test")"}"#,
            startup: problem == "startup" ? "provider_not_allowed" : nil)
        await #expect(throws: AssistantError.self) {
            _ = try await cli.client.models()
            try await cli.client.plan(ClaudeCLITests.turn, model: problem == "missingModel" ? "removed" : "claude-test")
            { _ in
                Issue.record("Unexpected reply")
            }
        }
        #expect(try cli.userFrames().isEmpty)
        let frames = try cli.lines("input")
        #expect(!frames.isEmpty)
        #expect(!frames.joined().contains("synthetic"))
        #expect(!frames.joined().contains("AQID"))
    }
}
