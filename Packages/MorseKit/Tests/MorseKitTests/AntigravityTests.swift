import Foundation
import MorseCore
import Testing

@testable import MorseModels

/// A local executable in place of Google's CLI. Exercises real pipes, framing and
/// cancellation without calling Google or touching anyone's Antigravity profile.
private struct TestAgent {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    let client: Antigravity

    init(_ replies: String, timeout: TimeInterval = 5) throws {
        let executable = root.appending(path: "fake agy")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let script = """
            #!/bin/sh
            set -eu
            capture="$(dirname "$0")/input"
            receive() { IFS= read -r line; printf '%s\\n' "$line" >> "$capture"; }
            receive
            echo '{"jsonrpc":"2.0","id":1,"result":{"protocolVersion":1,"agentInfo":{"name":"Antigravity ACP Server","version":"1.5.30"},"authMethods":[{"id":"oauth-personal"}],"agentCapabilities":{"auth":{"logout":{}}}}}'
            \(replies)
            """
        try Data(script.utf8).write(to: executable)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
        client = Antigravity(executable: executable, profile: root.appending(path: "profile"), timeout: timeout)
    }

    func requests() throws -> [[String: Any]] {
        try String(contentsOf: root.appending(path: "input"), encoding: .utf8).split(separator: "\n").map { line in
            try #require(try JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any])
        }
    }

    func remove() { try? FileManager.default.removeItem(at: root) }
}

@Suite struct AntigravityTests {
    private static let catalog = """
        receive
        echo '{"jsonrpc":"2.0","id":2,"result":{"sessionId":"one","configOptions":[{"id":"model","type":"select","currentValue":"a","options":[{"value":"a","name":"First"},{"group":"More","options":[{"value":"b","name":"Second"},{"value":"b","name":"Duplicate"}]}]}]}}'
        """

    @Test("The picker lists only this agent’s models, in order, without signing in or sending a prompt")
    func catalog() async throws {
        let agent = try TestAgent(Self.catalog)
        defer { agent.remove() }
        let models = try await agent.client.models()
        #expect(models.map(\.id) == ["a", "b"])
        #expect(models.map(\.name) == ["First", "Second"])
        let requests = try agent.requests()
        #expect(requests.compactMap { $0["method"] as? String } == ["initialize", "session/new"])
    }

    @Test("An expired sign-in is reported without opening a browser or showing CLI diagnostics")
    func signedOut() async throws {
        let agent = try TestAgent(
            """
            receive
            echo '{"jsonrpc":"2.0","id":2,"error":{"code":-32000,"message":"private diagnostic"}}'
            """)
        defer { agent.remove() }
        await #expect(throws: AntigravityError.signIn) { try await agent.client.models() }
        #expect(try agent.requests().compactMap { $0["method"] as? String } == ["initialize", "session/new"])
    }

    @Test("A session without any model catalog is incompatible")
    func missingCatalog() async throws {
        let agent = try TestAgent("receive\necho '{\"jsonrpc\":\"2.0\",\"id\":2,\"result\":{\"sessionId\":\"one\"}}'")
        defer { agent.remove() }
        await #expect(throws: AntigravityError.incompatible) { _ = try await agent.client.models() }
    }

    @Test("Sign-in allows the CLI’s browser prompt and an empty acknowledgement", arguments: ["{}", "null"])
    func connect(_ reply: String) async throws {
        let agent = try TestAgent(
            """
            receive
            echo 'Open the following link to authenticate the ACP server: https://accounts.google.com/ignored'
            echo '{"jsonrpc":"2.0","id":2,"result":\(reply)}'
            """)
        defer { agent.remove() }
        try await agent.client.signIn()
        let requests = try agent.requests()
        #expect(requests.compactMap { $0["method"] as? String } == ["initialize", "authenticate"])
        let auth = try #require(requests.first { $0["method"] as? String == "authenticate" })
        #expect(auth["params"] as? [String: String] == ["methodId": "oauth-personal"])
    }

    @Test("Each call isolates its workspace, denies tools, and inherits no API key or customizations")
    func isolated() async throws {
        let agent = try TestAgent(
            """
            test "$HOME" = "$(dirname "$0")/profile"
            test "$PATH" = /usr/bin:/bin:/usr/sbin:/sbin
            test -z "${GEMINI_API_KEY:-}"
            test "$GEMINI_HOME" = "$HOME/.gemini"
            printf '%s\\n' "$@" > "$HOME/flags"
            \(Self.catalog)
            """)
        defer { agent.remove() }
        _ = try await agent.client.models()
        let profile = agent.root.appending(path: "profile")
        let flags = try String(contentsOf: profile.appending(path: "flags"), encoding: .utf8)
        #expect(flags.hasPrefix("acp\n"))
        #expect(flags.contains("--agent\nmorse-ask\n"))
        #expect(flags.contains("--disable-telemetry\n"))
        #expect(flags.contains("--sandbox\n"))
        #expect(!flags.contains("skip-permissions"))
        let settings = try Data(contentsOf: profile.appending(path: ".gemini/morse-ask/settings.json"))
        let config = try #require(try JSONSerialization.jsonObject(with: settings) as? [String: Any])
        #expect((config["auth"] as? [String: String])?["type"] == "oauth-personal")
        let deny = try #require((config["permissions"] as? [String: [String]])?["deny"])
        #expect(
            Set(deny) == [
                "command(*)", "unsandboxed(*)", "read_file(*)", "write_file(*)", "read_url(*)", "execute_url(*)",
                "mcp(*)",
            ])
        let requests = try agent.requests()
        let start = try #require(requests.last?["params"] as? [String: Any])
        let workspace = try #require(start["cwd"] as? String)
        #expect(!FileManager.default.fileExists(atPath: workspace))
        #expect((start["mcpServers"] as? [String]) == [])
    }

    @Test("The chosen model receives only the spoken conversation. Thoughts and other sessions stay silent")
    func ask() async throws {
        let agent = try TestAgent(
            """
            \(Self.catalog)
            receive
            echo '{"jsonrpc":"2.0","id":3,"result":{"configOptions":[{"id":"model","type":"select","currentValue":"b"}]}}'
            receive
            echo '{"jsonrpc":"2.0","method":"session/update","params":{"sessionId":"other","update":{"sessionUpdate":"agent_message_chunk","content":{"type":"text","text":"wrong"}}}}'
            echo '{"jsonrpc":"2.0","method":"session/update","params":{"sessionId":"one","update":{"sessionUpdate":"agent_thought_chunk","content":{"type":"text","text":"private"}}}}'
            echo '{"jsonrpc":"2.0","method":"session/update","params":{"sessionId":"one","update":{"sessionUpdate":"agent_message_chunk","content":{"type":"text","text":"Twice "}}}}'
            echo '{"jsonrpc":"2.0","method":"session/update","params":{"sessionId":"one","update":{"sessionUpdate":"agent_message_chunk","content":{"type":"text","text":"a week."}}}}'
            echo '{"jsonrpc":"2.0","id":4,"result":{"stopReason":"end_turn"}}'
            """)
        defer { agent.remove() }
        let screen = Screen(app: "PrivateApp", title: "PrivateTitle", picture: Data("PrivatePicture".utf8))
        var question = Question(
            text: "How often?", screen: screen, capabilities: Capabilities(cloud: true, actions: true))
        question.history = [Exchange(question: "What do seedlings need?", answer: "Water.")]
        question.round = ToolRound(text: "PrivateTool", calls: [], results: ["PrivateResult"])
        let assistant = AntigravityAssistant(name: "b", client: agent.client)
        var events: [AssistantEvent] = []
        for try await event in assistant.events(question) { events.append(event) }
        #expect(events == [.text("Twice "), .text("a week.")])
        let requests = try agent.requests()
        #expect(
            requests.compactMap { $0["method"] as? String } == [
                "initialize", "session/new", "session/set_config_option", "session/prompt",
            ])
        let selection = try #require(requests.first { $0["method"] as? String == "session/set_config_option" })
        #expect(selection["params"] as? [String: String] == ["sessionId": "one", "configId": "model", "value": "b"])
        let params = try #require(requests.last?["params"] as? [String: Any])
        #expect(params["sessionId"] as? String == "one")
        let prompt = try #require(params["prompt"] as? [[String: String]])
        #expect(prompt.count == 1)
        #expect(prompt.first?["type"] == "text")
        let text = try #require(prompt.first?["text"])
        #expect(text.contains("What do seedlings need?") && text.contains("Water.") && text.contains("How often?"))
        #expect(!text.contains("Private") && !text.contains(screen.picture!.base64EncodedString()))
    }

    @Test(
        "An unavailable model or rejected selection never sends the question to a fallback", arguments: ["gone", "b"])
    func unavailable(_ model: String) async throws {
        let agent = try TestAgent(
            """
            \(Self.catalog)
            receive
            echo '{"jsonrpc":"2.0","id":3,"result":{"configOptions":[{"id":"model","type":"select","currentValue":"a"}]}}'
            receive
            """)
        defer { agent.remove() }
        let assistant = AntigravityAssistant(name: model, client: agent.client)
        await #expect(throws: AssistantError.badModel) {
            for try await _ in assistant.answer(Question(text: "Don't send this.")) {}
        }
        #expect(try !agent.requests().contains { $0["method"] as? String == "session/prompt" })
    }

    @Test(
        "A permission request, tool call or refusal ends the turn without approving or executing anything",
        arguments: [
            #"{"jsonrpc":"2.0","id":3,"result":{"stopReason":"refusal"}}"#,
            #"{"id":7,"jsonrpc":"2.0","method":"session/request_permission","params":{"sessionId":"one"}}"#,
            #"{"jsonrpc":"2.0","method":"session/update","params":{"sessionId":"one","update":{"sessionUpdate":"tool_call"}}}"#,
        ])
    func noTools(_ request: String) async throws {
        let agent = try TestAgent(
            """
            \(Self.catalog)
            receive
            echo '\(request)'
            receive
            """)
        defer { agent.remove() }
        let assistant = AntigravityAssistant(name: "a", client: agent.client)
        await #expect(throws: AssistantError.refused) {
            for try await _ in assistant.answer(Question(text: "Question")) {}
        }
        #expect(try agent.requests().allSatisfy { $0["result"] == nil })
    }

    @Test("Stopping a reply cancels the agent turn and releases the CLI for another question")
    func stop() async throws {
        let agent = try TestAgent(
            """
            \(Self.catalog)
            receive
            echo '{"jsonrpc":"2.0","method":"session/update","params":{"sessionId":"one","update":{"sessionUpdate":"agent_message_chunk","content":{"type":"text","text":"First."}}}}'
            receive
            """)
        defer { agent.remove() }
        let (heard, first) = AsyncStream<Void>.makeStream()
        let assistant = AntigravityAssistant(name: "a", client: agent.client)
        let pending = Task {
            defer { first.finish() }
            for try await _ in assistant.events(Question(text: "Question")) { first.finish() }
        }
        for await _ in heard {}
        pending.cancel()
        try await pending.value
        _ = try await agent.client.models()
        let requests = try agent.requests()
        #expect(
            requests.compactMap { $0["method"] as? String } == [
                "initialize", "session/new", "session/prompt", "session/cancel", "initialize", "session/new",
            ])
        let cancel = try #require(requests.first { $0["method"] as? String == "session/cancel" })
        #expect(cancel["params"] as? [String: String] == ["sessionId": "one"])
        #expect(cancel["id"] == nil)
    }

    @Test("A stalled agent times out and leaves no workspace behind")
    func deadline() async throws {
        let agent = try TestAgent("receive\nreceive", timeout: 0.4)
        defer { agent.remove() }
        await #expect(throws: AssistantError.timeout) { _ = try await agent.client.models() }
        let start = try #require(try agent.requests().last?["params"] as? [String: Any])
        let workspace = try #require(start["cwd"] as? String)
        #expect(!FileManager.default.fileExists(atPath: workspace))
    }

    @Test(
        "Broken replies do not speak or log the agent's error payload",
        arguments: [
            #"{"jsonrpc":"2.0","id":3,"result":{"stopReason":"max_tokens"}}"#,
            #"{"jsonrpc":"2.0","id":3,"result":{"stopReason":"cancelled"}}"#,
            "private diagnostic",
            #"{"jsonrpc":"2.0","id":3,"result":{"stopReason":"end_turn"}}"#,
        ])
    func broken(_ response: String) async throws {
        let agent = try TestAgent(
            """
            \(Self.catalog)
            receive
            echo '\(response)'
            """)
        defer { agent.remove() }
        let assistant = AntigravityAssistant(name: "a", client: agent.client)
        await #expect(throws: AssistantError.cutOff) {
            for try await _ in assistant.answer(Question(text: "Question")) { Issue.record("Unexpected text") }
        }
    }

    @Test("A hook or tool server in the Ask profile blocks the launch", arguments: ["hooks.json", "mcp_config.json"])
    func customizations(_ name: String) async throws {
        let agent = try TestAgent(Self.catalog)
        defer { agent.remove() }
        let config = agent.root.appending(path: "profile/.gemini/config")
        try FileManager.default.createDirectory(at: config, withIntermediateDirectories: true)
        try Data("unexpected customization".utf8).write(to: config.appending(path: name))
        await #expect(throws: AntigravityError.customizations) { _ = try await agent.client.models() }
        #expect(!FileManager.default.fileExists(atPath: agent.root.appending(path: "input").path))
    }

    @Test("Models with identical names can be told apart and a blank ID cannot turn on Ask")
    func distinctChoices() async throws {
        let agent = try TestAgent(
            """
            receive
            echo '{"jsonrpc":"2.0","id":2,"result":{"sessionId":"one","configOptions":[{"id":"choice","category":"model","type":"select","options":[{"value":" ","name":"Bad"},{"value":"fast","name":"Gemini"},{"value":"deep","name":"Gemini"},{"value":"fallback","name":""}]}]}}'
            """)
        defer { agent.remove() }
        let models = try await agent.client.models()
        #expect(models.map(\.id) == ["fast", "deep", "fallback"])
        #expect(models.map(\.name) == ["Gemini", "Gemini (deep)", "fallback"])
    }

    @Test("A CLI using the earlier model list still selects the exact model before sending the question")
    func earlierModelList() async throws {
        let agent = try TestAgent(
            """
            receive
            echo '{"jsonrpc":"2.0","id":2,"result":{"sessionId":"one","models":{"availableModels":[{"modelId":"first","name":"First"},{"modelId":"second","name":"Second"}],"currentModelId":"first"}}}'
            receive
            echo '{"jsonrpc":"2.0","id":3,"result":null}'
            receive
            echo '{"jsonrpc":"2.0","method":"session/update","params":{"sessionId":"one","update":{"sessionUpdate":"agent_message_chunk","content":{"type":"text","text":"Yes."}}}}'
            echo '{"jsonrpc":"2.0","id":4,"result":{"stopReason":"end_turn"}}'
            """)
        defer { agent.remove() }
        let assistant = AntigravityAssistant(name: "second", client: agent.client)
        let answer = try await assistant.answer(Question(text: "Question")).reduce("", +)
        #expect(answer == "Yes.")
        let choice = try #require(try agent.requests().first { $0["method"] as? String == "session/set_model" })
        #expect(choice["params"] as? [String: String] == ["sessionId": "one", "modelId": "second"])
    }

    @Test("Without the installed CLI, Connect asks to install it and starts nothing")
    func missing() async throws {
        let path = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let client = Antigravity(executable: path.appending(path: "agy"), profile: path, timeout: 1)
        await #expect(throws: AntigravityError.missing) { _ = try await client.models() }
        #expect(!FileManager.default.fileExists(atPath: path.path))
        try FileManager.default.createDirectory(at: path.appending(path: "agy"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: path) }
        await #expect(throws: AntigravityError.missing) { _ = try await client.models() }
    }

    @Test("Only the CLI remembers sign-in across the next model check")
    func signInAndLoad() async throws {
        let agent = try TestAgent(
            """
            if test -f "$HOME/signed-in"; then
                \(Self.catalog)
            else
                receive
                case "$line" in
                    *'"authenticate"'*) touch "$HOME/signed-in"; echo '{"jsonrpc":"2.0","id":2,"result":{}}' ;;
                    *) echo '{"jsonrpc":"2.0","id":2,"error":{"code":-32000}}' ;;
                esac
            fi
            """)
        defer { agent.remove() }
        await #expect(throws: AntigravityError.signIn) { _ = try await agent.client.models() }
        try await agent.client.signIn()
        #expect(try await agent.client.models().map(\.id) == ["a", "b"])
        #expect(
            try agent.requests().compactMap { $0["method"] as? String } == [
                "initialize", "session/new", "initialize", "authenticate", "initialize", "session/new",
            ])
    }

    @Test("An explicit model rejection stops before the prompt, while a temporary outage is retryable")
    func modelRejected() async throws {
        for (code, expected) in [(-32602, AssistantError.badModel), (-32603, .unreachable)] {
            let agent = try TestAgent(
                """
                \(Self.catalog)
                receive
                echo '{"id":3,"jsonrpc":"2.0","error":{"code":\(code),"message":"private"}}'
                """)
            defer { agent.remove() }
            let assistant = AntigravityAssistant(name: "b", client: agent.client)
            await #expect(throws: expected) {
                for try await _ in assistant.answer(Question(text: "Question")) {}
            }
            #expect(try !agent.requests().contains { $0["method"] as? String == "session/prompt" })
        }
    }

    @Test("A mid-answer switch to a different model ends the turn")
    func changedModel() async throws {
        let agent = try TestAgent(
            """
            \(Self.catalog)
            receive
            echo '{"jsonrpc":"2.0","method":"session/update","params":{"sessionId":"one","update":{"sessionUpdate":"config_option_update","configOptions":[{"type":"select","id":"model","currentValue":"b"}]}}}'
            """)
        defer { agent.remove() }
        let assistant = AntigravityAssistant(name: "a", client: agent.client)
        await #expect(throws: AssistantError.badModel) {
            for try await _ in assistant.answer(Question(text: "Question")) {}
        }
    }

    @Test("A temporary failure preparing the CLI can be retried without selecting a new model")
    func failedLaunch() async throws {
        let agent = try TestAgent(Self.catalog)
        defer { agent.remove() }
        let profile = agent.root.appending(path: "profile")
        try Data().write(to: profile)
        let assistant = AntigravityAssistant(name: "a", client: agent.client)
        await #expect(throws: AssistantError.unreachable) {
            for try await _ in assistant.answer(Question(text: "Question")) {}
        }
        try FileManager.default.removeItem(at: profile)
        #expect(try await agent.client.models().count == 2)
    }
}
