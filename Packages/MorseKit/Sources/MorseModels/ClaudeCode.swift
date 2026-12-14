import Foundation
import MorseCore

public enum ClaudeCodeError: AgentSetupError {
    case missing, signIn, incompatible, configuration, customizations

    public var errorDescription: String? {
        switch self {
        case .missing: "Install Claude Code on this Mac, then try again."
        case .signIn: "Sign in to Claude Code in Terminal, then try again."
        case .incompatible: "Update Claude Code and try again."
        case .configuration: "Check your Claude Code settings in Terminal, then try again."
        case .customizations: "Ask requires Claude Code to run without hooks or tool servers."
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

    func ask(_ prompt: String, model: String, receive: @escaping @Sendable (String) -> Void) async throws {
        try await AgentProcess.run(on: queue, timeout: timeout ?? 90, launch: { try launch(in: $0) }) { pipe, _ in
            try ClaudeSession(pipe: pipe).ask(prompt, model: model, receive: receive)
        }
    }

    /// Like a spoken question, a reviewed coding task gets an isolated, single turn.
    /// Only the caller can decide whether to apply the resulting proposal.
    func propose(_ task: CodingRequest, model: String) async throws -> CodingProposal {
        let answer = try await AgentProcess.run(
            on: DispatchQueue(label: "fyi.savi.morse.proposal", qos: .userInitiated), timeout: timeout ?? 180,
            launch: { try launch(in: $0, instructions: CodingRequest.instructions) }
        ) { pipe, _ in
            var reply = ""
            try ClaudeSession(pipe: pipe).ask(task.reviewedText(), model: model) { reply += $0 }
            return reply
        }
        return try CodingProposal(answer: answer, source: task.source)
    }

    private func launch(in workspace: URL, instructions: String? = nil) throws -> Process {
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
            "CLAUDE_CODE_STARTUP_FAILURE_RESULTS": "1",
            "CLAUDE_CODE_DISABLE_ATTACHMENTS": "1", "CLAUDE_CODE_DISABLE_REFUSAL_FALLBACK": "1",
            "CLAUDE_CODE_DISABLE_MODEL_ACCESS_FALLBACK": "1", "CLAUDE_CODE_DISABLE_NONSTREAMING_FALLBACK": "1",
        ]
        // Safe mode keeps the CLI's sign-in while skipping user instructions, plugins and hooks.
        // The CLI can expand file mentions even with no tools. Disable attachments separately.
        // An empty fallback flag takes precedence over a managed fallback model on overload.
        process.arguments = [
            "-p", "--safe-mode", "--no-chrome", "--max-turns", "1", "--no-session-persistence",
            "--tools", "", "--strict-mcp-config", "--disallowedTools", "*", "--disable-slash-commands",
            "--input-format", "stream-json", "--output-format", "stream-json", "--verbose",
            "--include-partial-messages", "--permission-prompts", "none", "--setting-sources", "",
            "--fallback-model=", "--settings",
            #"{"disableAllHooks":true,"autoMemoryEnabled":false,"switchModelsOnFlag":false}"#,
            "--system-prompt",
            instructions ?? """
                You are Claude Code answering a spoken question in Morse. Give a few short, plain spoken sentences.
                Use only the conversation provided. You cannot see the screen, use tools or take actions.
                If the words clearly weren’t meant for you, say only [[pass]]. Never say the wake phrase.
                """,
        ]
        return process
    }
}

private struct ClaudeSession {
    private typealias Object = [String: Any]
    private let pipe: AgentProcess
    private let choices: [(model: ProviderModel, value: String)]
    var models: [ProviderModel] { choices.map { $0.model } }

    init(pipe: AgentProcess) throws {
        self.pipe = pipe
        let info = try Self.request("initialize", on: pipe)
        guard let account = info["account"] as? Object, let entries = info["models"] as? [Object] else {
            throw ClaudeCodeError.incompatible
        }
        // The CLI also lists models when signed out. External backends use their own credentials.
        let provider = account["apiProvider"] as? String ?? "firstParty"
        let external = !provider.isEmpty && provider != "firstParty" && provider != "none"
        let signedIn = ["tokenSource", "apiKeySource"].contains { key in
            guard let source = account[key] as? String else { return false }
            return !source.isEmpty && source != "none"
        }
        guard signedIn || external else { throw ClaudeCodeError.signIn }

        // Managed hooks can run even in safe mode with disableAllHooks. Check the effective policy
        // before giving the CLI any of the conversation.
        let hooks = try Self.request("get_hooks_listing", on: pipe)
        guard hooks["safeMode"] is Object, let policy = hooks["policy"] as? Object,
            policy["allDisabled"] as? Bool == true, policy["policyHookCount"] as? Int == 0,
            policy["policyUnreadable"] == nil
        else { throw ClaudeCodeError.customizations }
        let status = try Self.request("mcp_status", on: pipe)
        guard (status["mcpServers"] as? [Any])?.isEmpty == true else { throw ClaudeCodeError.customizations }

        // Supplying --model at launch would add even obsolete IDs to the catalog.
        // Prefer a named row for the default model, but keep a default-only account usable.
        let named = entries.filter { $0["value"] as? String != "default" }
        let defaults = entries.filter { $0["value"] as? String == "default" }
        var list = AgentModelList()
        choices = (named + defaults).compactMap { entry in
            guard let value = entry["value"] as? String, !value.isEmpty,
                value == value.trimmingCharacters(in: .whitespacesAndNewlines),
                let model = list.model(entry["resolvedModel"], value == "default" ? nil : entry["displayName"])
            else { return nil }
            return (model, value)
        }
        if !entries.isEmpty && choices.isEmpty { throw ClaudeCodeError.incompatible }
    }

    // Each of these requests happens once per process, so its subtype is also its ID.
    private static func request(_ subtype: String, on pipe: AgentProcess, model: String? = nil) throws -> Object {
        var request = ["subtype": subtype]
        request["model"] = model
        try pipe.send(["type": "control_request", "request_id": subtype, "request": request])
        var message = try read(pipe)
        while let type = message["type"] as? String, type == "system" || type == "keep_alive" {
            message = try read(pipe)
        }
        guard message["type"] as? String == "control_response",
            let response = message["response"] as? Object, response["request_id"] as? String == subtype
        else { throw ClaudeCodeError.incompatible }
        if model != nil, response["subtype"] as? String == "error" {
            throw failure(response["error_code"] as? String ?? "")
        }
        guard response["subtype"] as? String == "success", let info = response["response"] as? Object else {
            throw ClaudeCodeError.incompatible
        }
        return info
    }

    private static func read(_ pipe: AgentProcess) throws -> Object {
        let line = try pipe.line()
        guard let message = try? JSONSerialization.jsonObject(with: line) as? Object else {
            throw AssistantError.cutOff
        }
        if message["type"] as? String == "control_request" { throw AssistantError.refused }
        if message["type"] as? String == "result", let reason = message["startup_failure_reason"] as? String {
            switch reason {
            case "org_config_refused", "gateway_signin_required": throw ClaudeCodeError.signIn
            case "cli_version_too_old": throw ClaudeCodeError.incompatible
            case "config_file_invalid", "managed_settings_invalid", "provider_not_allowed", "org_pin_mismatch",
                "org_pin_api_key_conflict", "gateway_access_denied", "proxy_invalid":
                throw ClaudeCodeError.configuration
            default: throw AssistantError.unreachable
            }
        }
        return message
    }

    func ask(_ prompt: @autoclosure () throws -> String, model: String, receive: (String) -> Void) throws {
        guard let choice = choices.first(where: { $0.model.id == model }) else { throw AssistantError.badModel }
        let selected = try Self.request("set_model", on: pipe, model: choice.value)
        guard selected["model"] as? String == model else { throw AssistantError.badModel }
        // Keep file mentions inert even on versions that ignore the attachment setting.
        let text = try prompt().replacingOccurrences(of: "@", with: "＠")
        try pipe.send([
            "type": "user", "message": ["role": "user", "content": text],
            "session_id": "", "parent_tool_use_id": NSNull(),
        ])
        do {
            try stream(model: model, receive: receive)
        } catch let error where error is CancellationError || error as? AssistantError == .timeout {
            pipe.cancel(["type": "control_request", "request_id": "interrupt", "request": ["subtype": "interrupt"]])
            throw error
        }
    }

    private func stream(model: String, receive: (String) -> Void) throws {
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
                if subtype == "model_fallback" { throw AssistantError.badModel }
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
                if let block = event["content_block"] as? Object,
                    (block["type"] as? String)?.hasSuffix("tool_use") == true
                {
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
        case "authentication_failed", "auth_failed", "oauth_org_not_allowed", "verification_required",
            "cloud_credential_error":
            ClaudeCodeError.signIn
        case "model_not_found", "not_found", "restricted_by_org", "unavailable_for_account", "not_offered",
            "catalog_unknown", "model_not_current":
            AssistantError.badModel
        case "account_on_hold", "billing_error", "rate_limit", "overloaded", "credits_required": AssistantError.busy
        default: AssistantError.unreachable
        }
    }
}
