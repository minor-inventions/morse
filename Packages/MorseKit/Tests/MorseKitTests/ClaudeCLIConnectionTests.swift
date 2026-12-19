import Foundation
import Testing

@testable import MorseModels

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
        environment: [String: String] = [:], check: String = ""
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
            test -z "${CLAUDE_CODE_USE_POWERSHELL_TOOL:-}${CLAUDE_PLUGIN_ROOT:-}${OTEL_EXPORTER_OTLP_ENDPOINT:-}${CLAUDE_CODE_SESSION_ID:-}"
            test -z "${CLAUDECODE:-}${CLAUDE_CODE_MESSAGING_SOCKET:-}${UNRELATED_SECRET:-}"
            test "$TMPDIR" -ef "$PWD"
            test "$CLAUDE_CODE_STARTUP_FAILURE_RESULTS" = 1
            \(check)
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
                """)
        #expect(try await cli.client.models().count == 1)
        #expect(cli.client.billingRoute == "Amazon Bedrock")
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
        "Reject a first launch that disagrees with the configured billing route",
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
        #expect(try !cli.lines("input").joined().contains("synthetic"))
    }

    @Test(
        "The effective billing label uses fixed text and keeps private account details out of the picker",
        arguments: [
            (#"{"apiProvider":"firstParty","tokenSource":"claude.ai","email":"private"}"#, "Claude Code account"),
            (#"{"apiProvider":"firstParty","apiKeySource":"ANTHROPIC_API_KEY"}"#, "Anthropic API key"),
            (#"{"apiProvider":"vertex"}"#, "Google Vertex AI"),
            (#"{"apiProvider":"foundry"}"#, "Microsoft Foundry"),
            (#"{"apiProvider":"gateway"}"#, "Enterprise gateway"),
        ])
    func billing(account: String, label: String) async throws {
        let cli = try ClaudeFixture(scratch, account: account)
        #expect(cli.client.billingRoute == nil)
        _ = try await cli.client.models()
        #expect(cli.client.billingRoute == label)
    }

    @Test("Changing the CLI’s billing source after discovery stops before any user content")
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
        #expect(try !cli.lines("input").joined().contains("synthetic"))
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
        let frames = try cli.lines("input")
        #expect(!frames.isEmpty)
        #expect(!frames.joined().contains("synthetic"))
        #expect(!frames.joined().contains("AQID"))
    }
}
