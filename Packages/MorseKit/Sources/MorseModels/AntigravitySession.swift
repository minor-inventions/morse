import Foundation

/// Agent Client Protocol v1, one request at a time over the installed CLI's standard streams.
final class AntigravitySession {
    private typealias Object = [String: Any]
    private let pipe: AntigravityProcess
    private let workspace: URL
    private var nextID = 0

    init(pipe: AntigravityProcess, workspace: URL) throws {
        self.pipe = pipe
        self.workspace = workspace
        let hello = try request(
            "initialize",
            [
                "protocolVersion": 1,
                "clientInfo": ["name": "morse", "title": "Morse", "version": "1"],
                "clientCapabilities": ["fs": ["readTextFile": false, "writeTextFile": false], "terminal": false],
            ])
        guard hello["protocolVersion"] as? Int == 1,
            let methods = hello["authMethods"] as? [Object],
            methods.contains(where: { $0["id"] as? String == "oauth-personal" })
        else { throw AntigravityError.incompatible }
    }

    func authenticate() throws { _ = try request("authenticate", ["methodId": "oauth-personal"]) }

    struct Session {
        let id: String
        let models: [ProviderModel]
        let selected: String?
        let configID: String?
    }

    func start() throws -> Session {
        let result = try request("session/new", ["cwd": workspace.path, "mcpServers": []])
        guard let id = result["sessionId"] as? String, !id.isEmpty else { throw AntigravityError.incompatible }
        var seen = Set<String>()
        var names = Set<String>()
        func model(_ value: Any?, _ label: Any?) -> ProviderModel? {
            guard let key = value as? String, !key.isEmpty, key == key.trimmingCharacters(in: .whitespacesAndNewlines),
                seen.insert(key).inserted
            else { return nil }
            let title = (label as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let name = title.isEmpty ? key : title
            return ProviderModel(id: key, name: names.insert(name).inserted ? name : "\(name) (\(key))")
        }
        if let config = modelOption(result), let key = config["id"] as? String,
            let choices = config["options"] as? [Object]
        {
            let models = choices.flatMap { $0["options"] as? [Object] ?? [$0] }.compactMap {
                model($0["value"], $0["name"])
            }
            return Session(id: id, models: models, selected: config["currentValue"] as? String, configID: key)
        }
        // Earlier ACP servers advertise models separately.
        guard let legacy = result["models"] as? Object, let choices = legacy["availableModels"] as? [Object] else {
            throw AntigravityError.incompatible
        }
        let models = choices.compactMap { model($0["modelId"], $0["name"]) }
        return Session(id: id, models: models, selected: legacy["currentModelId"] as? String, configID: nil)
    }

    private func modelOption(_ result: Object) -> Object? {
        (result["configOptions"] as? [Object])?.first {
            $0["type"] as? String == "select"
                && ($0["category"] as? String == "model" || $0["id"] as? String == "model")
        }
    }

    func ask(_ question: Question, model: String, receive: (String) -> Void) throws {
        let session = try start()
        guard session.models.contains(where: { $0.id == model }) else { throw AssistantError.badModel }
        if model != session.selected {
            if let key = session.configID {
                let updated = try request(
                    "session/set_config_option",
                    [
                        "sessionId": session.id, "configId": key, "value": model,
                    ])
                guard modelOption(updated)?["currentValue"] as? String == model else { throw AssistantError.badModel }
            } else {
                _ = try request("session/set_model", ["sessionId": session.id, "modelId": model])
            }
        }
        // No prompt builders that can add a screen, tools or a previous tool result.
        var prompt = ""
        if !question.history.isEmpty {
            let history = try JSONSerialization.data(withJSONObject: AssistantPrompt.history(question))
            prompt = "Earlier in this conversation:\n\(String(decoding: history, as: UTF8.self))\n\n"
        }
        prompt += "Spoken question: \(question.text)"
        var bytes = 0
        let result = try request(
            "session/prompt",
            [
                "sessionId": session.id, "prompt": [["type": "text", "text": prompt]],
            ]
        ) { params in
            guard params["sessionId"] as? String == session.id, let update = params["update"] as? Object else { return }
            switch update["sessionUpdate"] as? String {
            case "agent_message_chunk":
                guard let content = update["content"] as? Object, content["type"] as? String == "text",
                    let text = content["text"] as? String, !text.isEmpty
                else { return }
                bytes += text.utf8.count
                guard bytes <= 128 * 1024 else { throw AssistantError.cutOff }
                receive(text)
            case "tool_call", "tool_call_update": throw AssistantError.refused
            case "config_option_update":
                if let current = modelOption(update)?["currentValue"] as? String, current != model {
                    throw AssistantError.badModel
                }
            default: break  // Thoughts, user echoes and status events are never spoken.
            }
        }
        switch result["stopReason"] as? String {
        case "end_turn" where bytes > 0: return
        case "refusal": throw AssistantError.refused
        // Only a local interruption cancels our job. A server that stops
        // independently didn't answer, so don't listen for a follow-up.
        default: throw AssistantError.cutOff
        }
    }

    private func request(_ method: String, _ params: Object, update: (Object) throws -> Void = { _ in }) throws
        -> Object
    {
        nextID += 1
        let rpc: Object = ["jsonrpc": "2.0", "id": nextID, "method": method, "params": params]
        var frame = try JSONSerialization.data(withJSONObject: rpc)
        frame.append(10)
        try pipe.send(frame)
        var finished = false
        defer {
            if !finished, method == "session/prompt", let id = params["sessionId"] as? String {
                pipe.cancel(session: id)
            }
        }
        while true {
            let line = try pipe.line()
            // Some CLI versions print the browser link on stdout. The CLI
            // opens it itself. Never display, log or follow it from Morse.
            if method == "authenticate",
                line.starts(with: "Open the following link to authenticate the ACP server: ".utf8)
            {
                continue
            }
            guard let reply = try? JSONSerialization.jsonObject(with: line) as? Object else {
                throw AssistantError.cutOff
            }
            if let event = reply["method"] as? String {
                // Morse exposes no server-callable methods, including permission approvals.
                guard reply["id"] == nil else { throw AssistantError.refused }
                if event == "session/update", let params = reply["params"] as? Object { try update(params) }
                continue
            }
            guard reply["id"] as? Int == nextID else { throw AssistantError.cutOff }
            finished = true
            if let error = reply["error"] as? Object {
                if error["code"] as? Int == -32000 { throw AntigravityError.signIn }
                if error["code"] as? Int == -32602,
                    method == "session/set_model" || method == "session/set_config_option"
                {
                    throw AssistantError.badModel
                }
                throw AssistantError.unreachable
            }
            if reply["result"] is NSNull, method == "authenticate" || method == "session/set_model" { return [:] }
            guard let result = reply["result"] as? Object else { throw AssistantError.cutOff }
            return result
        }
    }
}
