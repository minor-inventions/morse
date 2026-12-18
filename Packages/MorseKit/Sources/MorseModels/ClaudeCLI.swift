import Foundation
import Synchronization

/// Internal, injected only. No executable discovery or live account in app builds.
final class ClaudeCLI: Sendable {
    let executable: URL
    private let home: URL
    private let timeout: TimeInterval
    private let account = Mutex<[String: String]?>(nil)

    init(executable: URL, home: URL, timeout: TimeInterval = 90) {
        self.executable = executable
        self.home = home
        self.timeout = timeout
    }

    private let queue = DispatchQueue(label: "fyi.savi.morse.cli", qos: .userInitiated)

    func models() async throws -> [ProviderModel] {
        try await AgentProcess.run(on: queue, timeout: min(timeout, 20), launch: { self.launch(in: $0) }) {
            try self.session($0).models
        }
    }

    func plan(_ turn: PlannerTurn, model: String, receive: @escaping @Sendable (String) -> Void) async throws {
        try await AgentProcess.run(
            on: queue, timeout: timeout, launch: { self.launch(in: $0, instructions: turn.instructions) }
        ) { pipe in
            try self.session(pipe).plan(turn, model: model, receive: receive)
        }
    }

    /// Pin only the reported account metadata in memory. A refresh must never silently
    /// rebind a selected model to an API key, another workspace or a different backend.
    private func session(_ pipe: AgentProcess) throws -> ClaudeSession {
        let session = try ClaudeSession(pipe: pipe)
        try account.withLock { pinned in
            if let pinned, pinned != session.identity {
                throw AssistantError.notSetUp("The Claude Code account changed. Check the connection.")
            }
            pinned = session.identity
        }
        return session
    }

    private func launch(in workspace: URL, instructions: String? = nil) -> Process {
        let process = Process()
        process.executableURL = executable
        process.currentDirectoryURL = workspace
        process.environment = [
            "HOME": home.path, "TMPDIR": workspace.path,
            "PATH": "/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin:/usr/local/bin", "LANG": "en_US.UTF-8",
            "TERM": "dumb", "DISABLE_AUTOUPDATER": "1", "CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC": "1",
            "CLAUDE_CODE_STARTUP_FAILURE_RESULTS": "1", "CLAUDE_CODE_SKIP_PROMPT_HISTORY": "1",
            "CLAUDE_CODE_DISABLE_AGENT_VIEW": "1", "CLAUDE_CODE_DISABLE_BACKGROUND_TASKS": "1",
            "CLAUDE_CODE_DISABLE_ATTACHMENTS": "1", "CLAUDE_CODE_DISABLE_REFUSAL_FALLBACK": "1",
            "CLAUDE_CODE_DISABLE_MODEL_ACCESS_FALLBACK": "1", "CLAUDE_CODE_DISABLE_NONSTREAMING_FALLBACK": "1",
        ]
        // Safe mode keeps the CLI's sign-in while skipping user instructions, plugins and hooks.
        // The CLI can expand file mentions even with no tools. Disable attachments separately.
        // Request no fallback and independently reject any reported change of model.
        process.arguments = [
            "-p", "--safe-mode", "--no-chrome", "--max-turns", "1", "--no-session-persistence",
            "--tools", "", "--strict-mcp-config", "--disallowedTools", "*", "--disable-slash-commands",
            "--input-format", "stream-json", "--output-format", "stream-json", "--verbose",
            "--include-partial-messages", "--permission-prompts", "none", "--setting-sources", "",
            "--fallback-model=", "--settings",
            """
            {"disableAllHooks":true,"autoMemoryEnabled":false,"switchModelsOnFlag":false,\
            "disableClaudeAiConnectors":true,"remoteControlAtStartup":false}
            """,
            "--system-prompt-snapshot", "off",
        ]
        // Only the fixed grammar goes on argv. The entire task, screen and corrections use stdin.
        if let instructions { process.arguments?.append(contentsOf: ["--system-prompt", instructions]) }
        return process
    }
}

struct ClaudeCLIPlanner: Planner {
    let client: ClaudeCLI
    let model: String
    let provider = "Claude Code CLI"

    func plan(_ turn: PlannerTurn) -> AsyncThrowingStream<String, any Error> {
        AsyncThrowingStream { output in
            let reading = Task {
                do {
                    try await client.plan(turn, model: model) { output.yield($0) }
                    output.finish()
                } catch {
                    output.finish(throwing: error)
                }
            }
            output.onTermination = { _ in reading.cancel() }
        }
    }
}

private struct ClaudeSession {
    private typealias Object = [String: Any]
    private let pipe: AgentProcess
    let identity: [String: String]
    private let choices: [(model: ProviderModel, value: String)]
    var models: [ProviderModel] { choices.map { $0.model } }

    init(pipe: AgentProcess) throws {
        self.pipe = pipe
        let info = try Self.request("initialize", on: pipe)
        guard let account = info["account"] as? Object, let entries = info["models"] as? [Object] else {
            throw CLIError.incompatible
        }
        // The CLI also lists models when signed out. External backends use their own credentials.
        let provider = account["apiProvider"] as? String ?? "firstParty"
        let external = !provider.isEmpty && provider != "firstParty" && provider != "none"
        let signedIn = ["tokenSource", "apiKeySource"].contains { key in
            guard let source = account[key] as? String else { return false }
            return !source.isEmpty && source != "none"
        }
        guard signedIn || external else { throw CLIError.signIn }
        let fields = [
            "apiProvider", "tokenSource", "apiKeySource", "email", "organization", "orgId", "subscriptionType",
        ]
        identity = fields.reduce(into: [:]) { $0[$1] = account[$1] as? String }

        // Managed hooks can run even in safe mode with disableAllHooks. Check the effective policy
        // before giving the CLI any of the conversation.
        let hooks = try Self.request("get_hooks_listing", on: pipe)
        guard hooks["safeMode"] is Object, let policy = hooks["policy"] as? Object,
            policy["allDisabled"] as? Bool == true, policy["policyHookCount"] as? Int == 0,
            policy["policyUnreadable"] == nil
        else { throw CLIError.customizations }
        let status = try Self.request("mcp_status", on: pipe)
        guard (status["mcpServers"] as? [Any])?.isEmpty == true else { throw CLIError.customizations }

        // Supplying --model at launch would add even obsolete IDs to the catalog.
        // Prefer a named row for the default model, but keep a default-only account usable.
        let named = entries.filter { $0["value"] as? String != "default" }
        let defaults = entries.filter { $0["value"] as? String == "default" }
        var list = CLIModelList()
        choices = (named + defaults).compactMap { entry in
            guard let value = entry["value"] as? String, !value.isEmpty,
                value == value.trimmingCharacters(in: .whitespacesAndNewlines),
                let model = list.model(entry["resolvedModel"], value == "default" ? nil : entry["displayName"])
            else { return nil }
            return (model, value)
        }
        if !entries.isEmpty && choices.isEmpty { throw CLIError.incompatible }
    }

    // Each of these requests happens once per process, so its subtype is also its ID.
    private static func request(_ subtype: String, on pipe: AgentProcess, model: String? = nil) throws -> Object {
        var request = ["subtype": subtype]
        request["model"] = model
        try pipe.send(["type": "control_request", "request_id": subtype, "request": request])
        var message = try read(pipe)
        while let type = message["type"] as? String, type == "system" || type == "keep_alive" {
            if message["subtype"] as? String == "init" { throw CLIError.incompatible }
            message = try read(pipe)
        }
        guard message["type"] as? String == "control_response",
            let response = message["response"] as? Object, response["request_id"] as? String == subtype
        else { throw CLIError.incompatible }
        if model != nil, response["subtype"] as? String == "error" {
            throw failure(response["error_code"] as? String ?? "")
        }
        guard response["subtype"] as? String == "success", let info = response["response"] as? Object else {
            throw CLIError.incompatible
        }
        return info
    }

    private static func read(_ pipe: AgentProcess) throws -> Object {
        let line = try pipe.line()
        guard let message = try? JSONSerialization.jsonObject(with: line) as? Object else {
            throw AssistantError.cutOff
        }
        if message["type"] as? String == "control_request" { throw AssistantError.refused }
        if message["type"] as? String == "system" {
            switch message["subtype"] as? String {
            case "model_fallback": throw AssistantError.badModel
            case "model_refusal_fallback", "model_refusal_no_fallback": throw AssistantError.refused
            default: break
            }
        }
        if message["type"] as? String == "result", let reason = message["startup_failure_reason"] as? String {
            switch reason {
            case "org_config_refused", "gateway_signin_required": throw CLIError.signIn
            case "cli_version_too_old": throw CLIError.incompatible
            case "config_file_invalid", "managed_settings_invalid", "provider_not_allowed", "org_pin_mismatch",
                "org_pin_api_key_conflict", "gateway_access_denied", "proxy_invalid":
                throw CLIError.configuration
            default: throw AssistantError.unreachable
            }
        }
        return message
    }

    func plan(_ turn: PlannerTurn, model: String, receive: (String) -> Void) throws {
        guard let choice = choices.first(where: { $0.model.id == model }) else { throw AssistantError.badModel }
        let selected = try Self.request("set_model", on: pipe, model: choice.value)
        guard selected["model"] as? String == model else { throw AssistantError.badModel }
        // Also neutralize token-leading file mentions without rewriting email addresses.
        var blocks: [Object] = ([turn.text] + turn.corrections).map {
            ["type": "text", "text": $0.replacingOccurrences(of: #"(?<!\S)@"#, with: "＠", options: .regularExpression)]
        }
        if let frame = turn.frame {
            blocks.insert(
                [
                    "type": "image",
                    "source": ["type": "base64", "media_type": "image/jpeg", "data": frame.base64EncodedString()],
                ], at: 1)
        }
        try pipe.send([
            "type": "user", "message": ["role": "user", "content": blocks],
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
            if message["parent_tool_use_id"] is String { throw AssistantError.refused }
            switch message["type"] as? String {
            case "system":
                guard message["subtype"] as? String == "init" else { continue }
                guard message["model"] as? String == model else { throw AssistantError.badModel }
                for field in ["tools", "mcp_servers", "plugins", "skills"] {
                    guard (message[field] as? [Any])?.isEmpty == true else { throw AssistantError.refused }
                }
                confirmed = true
            case "assistant":
                if let error = message["error"] as? String { throw Self.failure(error) }
                if let reply = message["message"] as? Object, let blocks = reply["content"] as? [Object],
                    blocks.contains(where: { ($0["type"] as? String)?.hasSuffix("tool_use") == true })
                {
                    throw AssistantError.refused
                }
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
            CLIError.signIn
        case "model_not_found", "not_found", "restricted_by_org", "unavailable_for_account", "not_offered",
            "catalog_unknown", "model_not_current":
            AssistantError.badModel
        case "account_on_hold", "billing_error", "rate_limit", "overloaded", "credits_required": AssistantError.busy
        default: AssistantError.unreachable
        }
    }
}

private enum CLIError {
    static let signIn = AssistantError.notSetUp("Check your Claude Code sign-in in Terminal.")
    static let incompatible = AssistantError.notSetUp("This Claude Code version is incompatible.")
    static let configuration = AssistantError.notSetUp("Check Claude Code settings in Terminal.")
    static let customizations = AssistantError.notSetUp("Morse requires Claude Code without hooks or tool servers.")
}

/// Catalogs can have several aliases for one model or several models with the same label.
private struct CLIModelList {
    private var ids = Set<String>()
    private var names = Set<String>()

    mutating func model(_ value: Any?, _ label: Any?) -> ProviderModel? {
        guard let id = value as? String, !id.isEmpty, id == id.trimmingCharacters(in: .whitespacesAndNewlines),
            ids.insert(id).inserted
        else { return nil }
        let title = (label as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let name = title.isEmpty ? id : title
        return ProviderModel(
            id: id, name: names.insert(name).inserted ? name : "\(name) (\(id))", operations: [.assistant])
    }
}
