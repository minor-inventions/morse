import Foundation

public enum ClaudeCodeError: AgentSetupError {
    case missing, signIn, incompatible

    public var errorDescription: String? {
        switch self {
        case .missing: "Install Claude Code on this Mac, then try again."
        case .signIn: "Sign in to Claude Code in Terminal, then try again."
        case .incompatible: "Update Claude Code and try again."
        }
    }
}

/// The Agent SDK's command-line interface. Claude Code owns the account and billing.
struct ClaudeCode: SpokenAgent {
    private let queue = DispatchQueue(label: "fyi.savi.morse.claude-code", qos: .userInitiated)
    private let executable: URL?
    private let timeout: TimeInterval?

    init(executable: URL? = nil, timeout: TimeInterval? = nil) {
        self.executable = executable
        self.timeout = timeout
    }

    func models() async throws -> [ProviderModel] {
        try await AgentProcess.run(on: queue, timeout: timeout ?? 20, launch: { try launch(in: $0) }) { pipe, _ in
            try ClaudeSession(pipe: pipe).models
        }
    }

    func ask(_ question: Question, model: String, receive: @escaping @Sendable (String) -> Void) async throws {
        try await AgentProcess.run(
            on: queue, timeout: timeout ?? 90, launch: { try launch(in: $0, model: model) }
        ) { pipe, _ in
            let session = try ClaudeSession(pipe: pipe)
            guard session.models.contains(where: { $0.id == model }) else { throw AssistantError.badModel }
            try session.ask(question, model: model, receive: receive)
        }
    }

    private func launch(in workspace: URL, model: String? = nil) throws -> Process {
        guard let file = executable ?? AgentProcess.executable(named: "claude", mise: "claude"),
            AgentProcess.isExecutable(file)
        else { throw ClaudeCodeError.missing }
        let process = Process()
        process.executableURL = file
        process.currentDirectoryURL = workspace
        process.environment = [
            "HOME": FileManager.default.homeDirectoryForCurrentUser.path,
            "PATH": "/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin:/usr/local/bin", "LANG": "en_US.UTF-8",
            "TERM": "dumb", "DISABLE_AUTOUPDATER": "1", "CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC": "1",
            "CLAUDE_CODE_DISABLE_ATTACHMENTS": "1", "CLAUDE_CODE_DISABLE_REFUSAL_FALLBACK": "1",
            "CLAUDE_CODE_DISABLE_MODEL_ACCESS_FALLBACK": "1", "CLAUDE_CODE_DISABLE_NONSTREAMING_FALLBACK": "1",
        ]
        // Safe mode keeps the CLI's sign-in while skipping user instructions, plugins and hooks.
        // The CLI can expand file mentions even with no tools. Disable attachments separately.
        var arguments = [
            "-p", "--safe-mode", "--no-chrome", "--max-turns", "1", "--no-session-persistence",
            "--tools", "", "--strict-mcp-config", "--disallowedTools", "*", "--disable-slash-commands",
            "--input-format", "stream-json", "--output-format", "stream-json", "--verbose",
            "--include-partial-messages", "--permission-prompts", "none", "--setting-sources", "",
            "--settings",
            #"{"disableAllHooks":true,"autoMemoryEnabled":false,"fallbackModel":[],"switchModelsOnFlag":false}"#,
            "--system-prompt",
            """
            You are Claude Code answering a spoken question in Morse. Give a few short, plain spoken sentences.
            Use only the conversation provided. You cannot see the screen, use tools or take actions.
            If the words clearly weren’t meant for you, say only [[pass]]. Never say the wake phrase.
            """,
        ]
        if let model { arguments.append("--model=\(model)") }
        process.arguments = arguments
        return process
    }
}

private struct ClaudeSession {
    private typealias Object = [String: Any]
    private let pipe: AgentProcess
    let models: [ProviderModel]

    init(pipe: AgentProcess) throws {
        self.pipe = pipe
        try pipe.send(["type": "control_request", "request_id": "morse-1", "request": ["subtype": "initialize"]])
        while true {
            let message = try Self.read(pipe)
            if message["type"] as? String == "system" { continue }
            guard message["type"] as? String == "control_response",
                let response = message["response"] as? Object, response["request_id"] as? String == "morse-1",
                response["subtype"] as? String == "success", let info = response["response"] as? Object,
                let account = info["account"] as? Object, let entries = info["models"] as? [Object]
            else { throw ClaudeCodeError.incompatible }
            // The CLI also lists models when signed out. External backends use their own credentials.
            let provider = account["apiProvider"] as? String ?? "firstParty"
            let external = !provider.isEmpty && provider != "firstParty" && provider != "none"
            let signedIn = ["tokenSource", "apiKeySource"].contains { key in
                guard let source = account[key] as? String else { return false }
                return !source.isEmpty && source != "none"
            }
            guard signedIn || external else { throw ClaudeCodeError.signIn }
            var seen = Set<String>()
            // --model can add a custom row for any supplied string, even a retired model.
            // Require a named alias that resolves independently to the saved wire ID.
            models = entries.compactMap { entry in
                guard let alias = entry["value"] as? String, !alias.isEmpty, alias != "default",
                    let id = entry["resolvedModel"] as? String, !id.isEmpty, id != alias,
                    let title = entry["displayName"] as? String, !title.isEmpty, seen.insert(id).inserted
                else { return nil }
                return ProviderModel(id: id, name: title)
            }
            if !entries.isEmpty && models.isEmpty { throw ClaudeCodeError.incompatible }
            return
        }
    }

    private static func read(_ pipe: AgentProcess) throws -> Object {
        let line = try pipe.line()
        guard let message = try? JSONSerialization.jsonObject(with: line) as? Object else {
            throw AssistantError.cutOff
        }
        if message["type"] as? String == "control_request" { throw AssistantError.refused }
        return message
    }

    func ask(_ question: Question, model: String, receive: (String) -> Void) throws {
        // Keep file mentions inert even on versions that ignore the attachment setting.
        let prompt = try AssistantPrompt.spoken(question).replacingOccurrences(of: "@", with: "＠")
        try pipe.send([
            "type": "user", "message": ["role": "user", "content": prompt],
            "session_id": "", "parent_tool_use_id": NSNull(),
        ])
        var bytes = 0
        var confirmed = false
        while true {
            let message = try Self.read(pipe)
            if message["parent_tool_use_id"] is String { continue }
            switch message["type"] as? String {
            case "system":
                let subtype = message["subtype"] as? String
                if subtype == "model_refusal_fallback" || subtype == "model_refusal_no_fallback" {
                    throw AssistantError.refused
                }
                guard subtype == "init" else { continue }
                guard message["model"] as? String == model else { throw AssistantError.badModel }
                guard (message["tools"] as? [Any])?.isEmpty == true,
                    (message["mcp_servers"] as? [Any])?.isEmpty == true
                else { throw AssistantError.refused }
                confirmed = true
            case "assistant":
                if let error = message["error"] as? String { throw Self.failure(error) }
            case "stream_event":
                guard confirmed, let event = message["event"] as? Object else { throw AssistantError.cutOff }
                if let start = event["message"] as? Object, let actual = start["model"] as? String, actual != model {
                    throw AssistantError.badModel
                }
                if let block = event["content_block"] as? Object, block["type"] as? String == "tool_use" {
                    throw AssistantError.refused
                }
                guard event["type"] as? String == "content_block_delta", let delta = event["delta"] as? Object,
                    delta["type"] as? String == "text_delta", let text = delta["text"] as? String, !text.isEmpty
                else { continue }
                bytes += text.utf8.count
                guard bytes <= 128 * 1024 else { throw AssistantError.cutOff }
                receive(text)
            case "result":
                if message["stop_reason"] as? String == "refusal" { throw AssistantError.refused }
                guard message["subtype"] as? String == "success", message["is_error"] as? Bool == false,
                    message["stop_reason"] as? String == "end_turn", bytes > 0
                else { throw AssistantError.cutOff }
                return
            default: break
            }
        }
    }

    private static func failure(_ error: String) -> any Error {
        switch error {
        case "authentication_failed", "oauth_org_not_allowed", "verification_required", "cloud_credential_error":
            ClaudeCodeError.signIn
        case "model_not_found": AssistantError.badModel
        case "account_on_hold", "billing_error", "rate_limit", "overloaded": AssistantError.busy
        default: AssistantError.unreachable
        }
    }
}
