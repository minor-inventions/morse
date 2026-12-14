import Foundation

/// One newline-delimited app-server v2 session. Only accessed on the Codex dispatch queue.
final class CodexSession {
    private typealias Object = [String: Any]
    // Match only the CLI’s own global instructions. Project instructions must never accompany a turn.
    private static let globalInstructions = Set(
        ["AGENTS.md", "AGENTS.override.md"].map {
            FileManager.default.homeDirectoryForCurrentUser.appending(path: ".codex").appending(path: $0).path
        })
    private static let endpoint = "https://chatgpt.com/backend-api/"  // network-ok: Compare CLI configuration only.
    private let pipe: AgentProcess
    private var sequence = 0
    private var thread = ""
    private var servers: [String: [String: Bool]] = [:]

    init(_ pipe: AgentProcess) throws {
        self.pipe = pipe
        _ = try request(
            "initialize",
            [
                "clientInfo": ["name": "morse", "title": "Morse", "version": "1.0"],
                "capabilities": ["experimentalApi": true],
            ])
        try pipe.send(["method": "initialized"])
        // Codex merges configuration tables. An empty mcp_servers override would leave user servers enabled.
        let result = try request("config/read")
        guard let config = result["config"] as? Object, let flags = config["features"] as? Object,
            Codex.disabled.allSatisfy({ flags[$0] as? Bool == false }),
            flags["skip_host_skill_discovery"] as? Bool == true,
            config["web_search"] as? String == "disabled", config["model_provider"] as? String == "openai",
            config["chatgpt_base_url"] as? String == Self.endpoint,
            config["openai_base_url"] as? String == nil, (config["notify"] as? [String])?.isEmpty == true,
            let configured = config["mcp_servers"] as? Object
        else { throw CodexError.configuration }
        servers = configured.mapValues { _ in ["enabled": false] }
        let login = try request("account/read", ["refreshToken": false])
        guard let account = login["account"] as? Object, account["type"] as? String == "chatgpt"
        else { throw CodexError.signIn }
    }

    func models() throws -> [ProviderModel] {
        var list = AgentModelList()
        var models: [ProviderModel] = []
        for row in try pages("model/list") where row["hidden"] as? Bool != true {
            if let model = list.model(row["model"] ?? row["id"], row["displayName"]) {
                models.append(model)
            }
        }
        return models
    }

    func start(in directory: URL, model: String, instructions: String) throws {
        guard try models().contains(where: { $0.id == model }) else { throw AssistantError.badModel }
        let result = try request(
            "thread/start",
            [
                "ephemeral": true, "model": model, "modelProvider": "openai", "allowProviderModelFallback": false,
                "cwd": directory.path, "sandbox": "read-only", "approvalPolicy": "never", "environments": [],
                "baseInstructions": instructions, "developerInstructions": "", "dynamicTools": [],
                "useSearchMcp": false,
                "config": ["mcp_servers": servers],
            ])
        guard result["model"] as? String == model else { throw AssistantError.badModel }
        guard let info = result["thread"] as? Object, let id = info["id"] as? String, !id.isEmpty,
            info["ephemeral"] as? Bool == true, (info["environments"] as? [Any])?.isEmpty == true,
            result["modelProvider"] as? String == "openai", result["approvalPolicy"] as? String == "never",
            let sandbox = result["sandbox"] as? Object, sandbox["type"] as? String == "readOnly",
            sandbox["networkAccess"] as? Bool == false,
            let sources = result["instructionSources"] as? [String],
            sources.allSatisfy(Self.globalInstructions.contains)
        else { throw CodexError.configuration }
        thread = id
        let status = try pages("mcpServerStatus/list", ["threadId": id])
        guard status.allSatisfy({ $0["runtimeStatus"] as? String == "disabled" }) else {
            throw CodexError.configuration
        }
    }

    private func pages(_ method: String, _ params: Object = [:]) throws -> [Object] {
        var parameters = params
        parameters["limit"] = 100
        var rows: [Object] = []
        var seen = Set<String>()
        repeat {
            let result = try request(method, parameters)
            guard let page = result["data"] as? [Object] else { throw CodexError.incompatible }
            rows += page
            guard let cursor = result["nextCursor"] as? String, !cursor.isEmpty else { return rows }
            guard seen.insert(cursor).inserted else { throw AssistantError.cutOff }
            parameters["cursor"] = cursor
        } while seen.count < 50
        throw AssistantError.cutOff
    }

    private func request(_ method: String, _ params: Object = [:]) throws -> Object {
        sequence += 1
        try pipe.send(["id": sequence, "method": method, "params": params])
        while true {
            let frame = try read()
            guard frame["id"] as? Int == sequence else { continue }
            if let error = frame["error"] as? Object {
                if error["code"] as? Int == -32601 { throw CodexError.incompatible }
                throw AssistantError.unreachable
            }
            guard let result = frame["result"] as? Object else { throw CodexError.incompatible }
            return result
        }
    }

    private func read() throws -> Object {
        let data = try pipe.line()
        guard let frame = try? JSONSerialization.jsonObject(with: data) as? Object else { throw AssistantError.cutOff }
        // Never grant a server-initiated request, even if its id matches a pending client request.
        if frame["method"] != nil && frame["id"] != nil { throw CodexError.configuration }
        if frame["method"] as? String == "model/rerouted" { throw AssistantError.badModel }
        return frame
    }

    func answer(_ text: String, picture: Data?, receive: (String) -> Void) throws {
        var input = [["type": "text", "text": text]]
        if let picture {
            input.append(["type": "image", "url": "data:image/jpeg;base64,\(picture.base64EncodedString())"])
        }
        let result = try request("turn/start", ["threadId": thread, "input": input, "environments": []])
        guard let turn = result["turn"] as? Object, let id = turn["id"] as? String else {
            throw CodexError.incompatible
        }
        do {
            try stream(id, receive: receive)
        } catch {
            pipe.cancel([
                "id": sequence + 1, "method": "turn/interrupt", "params": ["threadId": thread, "turnId": id],
            ])
            throw error
        }
    }

    private func stream(_ id: String, receive: (String) -> Void) throws {
        var active: String?
        var sent = ""
        var answered = false
        var completed = Set<String>()
        while true {
            let frame = try read()
            guard let event = frame["method"] as? String, let params = frame["params"] as? Object,
                params["threadId"] as? String == thread
            else { continue }
            if event == "turn/completed", let turn = params["turn"] as? Object, turn["id"] as? String == id {
                if turn["status"] as? String != "completed" {
                    let error = turn["error"] as? Object
                    switch error?["codexErrorInfo"] as? String {
                    case "usageLimitExceeded", "rateLimitExceeded", "serverOverloaded": throw AssistantError.busy
                    case "modelNotFound": throw AssistantError.badModel
                    case "unauthorized": throw CodexError.signIn
                    default: throw AssistantError.cutOff
                    }
                }
                guard active == nil, answered else { throw AssistantError.cutOff }
                return
            }
            guard params["turnId"] as? String == id else { continue }
            switch event {
            case "item/started", "item/completed":
                guard let item = params["item"] as? Object, let key = item["id"] as? String else {
                    throw AssistantError.cutOff
                }
                switch item["type"] as? String {
                case "reasoning", "userMessage", "plan": continue
                case "agentMessage": break
                default: throw CodexError.configuration
                }
                if let phase = item["phase"] as? String, phase != "final_answer" && phase != "partial_answer" {
                    continue
                }
                guard !completed.contains(key) else { continue }
                if event == "item/started" {
                    guard active == nil else { throw AssistantError.cutOff }
                    active = key
                } else {
                    guard active == nil || active == key, let text = item["text"] as? String,
                        text.utf8.starts(with: sent.utf8)
                    else { throw AssistantError.cutOff }
                    // A completion repeats the full text, sometimes with a final suffix never sent as a delta.
                    if text.utf8.count > sent.utf8.count {
                        receive(String(decoding: text.utf8.dropFirst(sent.utf8.count), as: UTF8.self))
                    }
                    answered = answered || !text.isEmpty
                    completed.insert(key)
                    active = nil
                    sent = ""
                }
            case "item/agentMessage/delta":
                guard let active, params["itemId"] as? String == active, let delta = params["delta"] as? String,
                    !delta.isEmpty
                else { continue }
                sent += delta
                receive(delta)
            default: continue
            }
        }
    }
}
