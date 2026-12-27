import CryptoKit
import Foundation
import MorseChatGPT
import MorseModelCore

/// One planning turn of the computer-use agent as it goes to the planner model: the fixed
/// instructions, this turn's text (task, numbered controls, recent steps) and the newest
/// picture of the screen. Held in memory for the turn only, never logged.
public struct PlannerTurn: Sendable {
    public var instructions: String
    public var text: String
    /// A JPEG of the whole screen, or nil when Morse may not capture it.
    public var frame: Data?
    /// Later user messages in this task, oldest first. Separate from screen content and steps.
    public var corrections: [String]
    /// Told the request's size and how much of it the provider read from its prompt cache,
    /// when the provider says. Counts only.
    public var cache: (@Sendable (TokenCounts) -> Void)?

    public init(
        instructions: String, text: String, frame: Data?, corrections: [String] = [],
        cache: (@Sendable (TokenCounts) -> Void)? = nil
    ) {
        self.instructions = instructions
        self.text = text
        self.frame = frame
        self.corrections = corrections
        self.cache = cache
    }

    func messages(_ content: [[String: Any]], textType: String) -> [[String: Any]] {
        var messages: [[String: Any]] = [["role": "user", "content": content]]
        for text in corrections {
            messages.append(["role": "user", "content": [["type": textType, "text": text]]])
        }
        return messages
    }
}

/// One request's size in tokens, as the provider counted it.
public struct TokenCounts: Sendable, Equatable {
    /// The whole prompt: instructions, text and picture.
    public var prompt: Int
    /// The part of the prompt read from the cache.
    public var cached: Int
    /// What the model wrote, thinking included, when the provider says.
    public var output: Int?
    /// The part of `output` spent thinking, when the provider says.
    public var thinking: Int?

    public init(prompt: Int, cached: Int, output: Int? = nil, thinking: Int? = nil) {
        self.prompt = prompt
        self.cached = cached
        self.output = output
        self.thinking = thinking
    }
}

/// A model that writes computer-use commands, one per line. Its reply arrives as text pieces,
/// in order, as the model writes them; a reply cut off before the provider said it ended
/// throws at the end, so the caller never acts on half a line it can't trust.
public protocol Planner: Sendable {
    /// The name of the selected destination.
    var provider: String { get }
    /// The provider's model id.
    var model: String { get }
    /// How long a reply may say nothing before it's taken for one that won't come.
    var patience: Duration { get }
    /// A task-scoped connection can decline prior chat before the history is read.
    func task(_ request: String, withHistory: @autoclosure () -> String) -> String
    func plan(_ turn: PlannerTurn) -> AsyncThrowingStream<String, any Error>
    /// Opens the connection the first turn will ride (`Warmup`), while the user is still
    /// talking: no key, request or screen goes with it. How long it took, or nil.
    func warm() async -> Duration?
}

extension Planner {
    public var patience: Duration { Planners.patience(for: nil) }
    public func task(_ request: String, withHistory: @autoclosure () -> String) -> String { withHistory() }
    public func warm() async -> Duration? { nil }
}

/// A conversation belongs to one foreground request. Other planners remain stateless.
package protocol SessionPlanner: Planner {
    func openSession() -> any PlannerSession
}

package protocol PlannerSession: Sendable {
    func plan(_ turn: PlannerTurn) -> AsyncThrowingStream<String, any Error>
    func close() async
}

/// The planners Morse has, each a thin client of one provider's streaming API.
public enum Planners {
    /// A stream can go quiet between events while the model thinks.
    static func timeout(for effort: ThinkingEffort?) -> TimeInterval {
        switch effort {
        case .high, .xhigh, .max: 120
        default: 30
        }
    }

    /// Shared by ChatGPT and OpenAI Assistant requests. Dictation cleanup has its own defaults.
    package static func openAIEffort(model: String, override: ThinkingEffort? = nil) -> ThinkingEffort? {
        override ?? (model == CleanupModel.gptTerra.id ? .low : nil)
    }

    /// OpenAI's Responses API, with the user's API key.
    public static func openAI(model: String, key: String, http: any HTTP = URLSession.cleanup) -> any Planner {
        ResponsesPlanner(model: model, access: .key(key), http: http, effort: openAIEffort(model: model))
    }

    /// Anthropic's Messages API, with the user's API key.
    public static func anthropic(model: String, key: String, http: any HTTP = URLSession.cleanup) -> any Planner {
        AnthropicPlanner(model: model, key: key, http: http)
    }
}

extension ModelProviders {
    /// The Responses API with a signed-in ChatGPT plan: `store` off, streamed, the
    /// instructions in `instructions` (no system-role input). `renew: false` for a process
    /// other than the app, which uses the current token and never rotates it.
    public func planner(chatGPT id: UUID, model: String, renew: Bool = true) -> any Planner {
        chatGPTPlanner(id, model: model, renew: renew, effort: nil)
    }

    #if DEBUG
        /// The model comparison includes omitting effort entirely, even on Terra.
        package func benchmarkPlanner(_ id: UUID, model: String, effort: ThinkingEffort?) -> any Planner {
            ResponsesPlanner(model: model, access: .plan(id, chatGPT, renew: true), http: http, effort: effort)
        }
    #endif

    private func chatGPTPlanner(
        _ id: UUID, model: String, renew: Bool, effort: ThinkingEffort?
    ) -> ResponsesPlanner {
        ResponsesPlanner(
            model: model, access: .plan(id, chatGPT, renew: renew), http: http,
            effort: Planners.openAIEffort(model: model, override: effort))
    }
}

extension ModelProviders {
    /// Resolve the same adapter advertised by the provider.
    public func planner(for selection: ModelSelection, effort: ThinkingEffort? = nil) throws -> any Planner {
        let model = selection.modelID
        guard !model.isEmpty else { throw AssistantError(CleanupError.noModel) }
        let override = effort.flatMap { selection.supportedEfforts.contains($0) ? $0 : nil }
        switch selection.connection {
        case .claudeCLI:
            guard let claudeCLI else { throw AssistantError.notSetUp("Claude Code is unavailable.") }
            return ClaudeCLIPlanner(client: claudeCLI, model: model)
        case .chatGPT(let id):
            return chatGPTPlanner(id, model: model, renew: true, effort: override)
        case .api(let provider):
            guard provider.assistant != nil else { throw AssistantError.badModel }
            let key = try apiKey(for: selection.connection)
            switch provider.assistant {
            case .openRouter:
                return OpenRouterPlanner(model: model, key: key, http: http, catalog: router, effort: override)
            case .chatGPT, .claudeCLI, nil: throw AssistantError.badModel
            case .openAI:
                return ResponsesPlanner(
                    model: model, access: .key(key), http: http,
                    effort: Planners.openAIEffort(model: model, override: override))
            case .anthropic:
                return AnthropicPlanner(
                    model: model, key: key, http: http, effort: override)
            }
        }
    }
}

extension AssistantSettings {
    /// The computer-use planner for the assistant's current model.
    public func makePlanner() throws -> any Planner {
        guard let selection else { throw AssistantError.notSetUp("Pick a model for the assistant in Settings.") }
        return try providers.planner(for: selection, effort: effort(for: selection))
    }
}

struct ResponsesPlanner: Planner {
    enum Access: Sendable {
        case key(String)
        case plan(UUID, ChatGPTAccounts, renew: Bool)
    }

    let model: String
    let access: Access
    let http: any HTTP
    var effort: ThinkingEffort?
    var patience: Duration { Planners.patience(for: effort) }

    var provider: String {
        if case .plan = access { return "ChatGPT" }
        return "OpenAI"
    }

    /// A ChatGPT plan's turns go to the same address as a key's.
    func warm() async -> Duration? {
        await Warmup.connect(to: OpenAICompatibleCleanup.openAI, http: http)
    }

    func plan(_ turn: PlannerTurn) -> AsyncThrowingStream<String, any Error> {
        AsyncThrowingStream { output in
            let reading = Task {
                do {
                    switch access {
                    case .key(let key):
                        let request = try request(turn, token: key)
                        try await http.planResponse(
                            request, reject: Self.rejectKeyed, separateParts: true, usage: Self.usage(turn)
                        ) { output.yield($0) }
                    case .plan(let id, let accounts, let renew):
                        try await accounts.withAccess(to: id, renew: renew) { token in
                            let request = try request(turn, token: token)
                            try await http.planResponse(request, separateParts: true, usage: Self.usage(turn)) {
                                output.yield($0)
                            }
                        }
                    }
                    output.finish()
                } catch let error as ChatGPTError {
                    output.finish(throwing: AssistantError.notSetUp(error.localizedDescription))
                } catch let error as URLError {
                    // The plan's access already maps these; a key's request doesn't go through it.
                    output.finish(
                        throwing: Task.isCancelled || error.code == .cancelled
                            ? CancellationError() : AssistantError(CleanupError(error)))
                } catch {
                    output.finish(throwing: error)
                }
            }
            output.onTermination = { _ in reading.cancel() }
        }
    }

    /// Requests that start the same way share a key, so OpenAI sends them to a server that
    /// already holds that start in its prompt cache. Made from the fixed instructions alone:
    /// nothing the user said or has on screen.
    static func cacheKey(_ instructions: String) -> String {
        let digest = SHA256.hash(data: Data(instructions.utf8))
        return "morse-" + digest.prefix(8).map { String(format: "%02x", $0) }.joined()
    }

    static func usage(_ turn: PlannerTurn) -> ([String: Any]) -> Void {
        { counts in
            guard let prompt = counts["input_tokens"] as? Int else { return }
            let input = counts["input_tokens_details"] as? [String: Any]
            let output = counts["output_tokens_details"] as? [String: Any]
            turn.cache?(
                TokenCounts(
                    prompt: prompt, cached: input?["cached_tokens"] as? Int ?? 0,
                    output: counts["output_tokens"] as? Int, thinking: output?["reasoning_tokens"] as? Int))
        }
    }

    /// ChatGPT effort is resolved when the planner is created. API keys also
    /// use the model catalog's low-latency defaults.
    func request(_ turn: PlannerTurn, token: String) throws -> URLRequest {
        var content: [[String: Any]] = [["type": "input_text", "text": turn.text]]
        if let frame = turn.frame {
            content.append([
                "type": "input_image", "image_url": "data:image/jpeg;base64,\(frame.base64EncodedString())",
            ])
        }
        var body: [String: Any] = [
            "model": model, "instructions": turn.instructions,
            "input": turn.messages(content, textType: "input_text"), "store": false, "stream": true,
            "prompt_cache_key": Self.cacheKey(turn.instructions),
        ]
        if let effort {
            body["reasoning"] = ["effort": effort.rawValue]
        } else if case .key = access, let standard = CleanupProvider.openAI.model(model)?.reasoningEffort {
            body["reasoning"] = ["effort": standard]
        }
        return try URLSession.request(
            OpenAICompatibleCleanup.openAI.appending(path: "responses"),
            headers: ["Authorization": "Bearer \(token)"], body: body, timeout: Planners.timeout(for: effort))
    }

    /// An API key's errors: the usual status mapping, never the server's text.
    static func streamFailure(_ body: Data) -> AssistantError {
        AssistantError.streamFailure(body)
    }

    static func rejectKeyed(status: Int?, body: Data) throws -> Never {
        guard let status else { throw streamFailure(body) }
        do {
            try URLSession.check(status, body, refine: { _, _ in nil })
        } catch let error as CleanupError {
            throw AssistantError(error)
        }
        throw AssistantError.server(status)
    }
}

struct AnthropicPlanner: Planner {
    let model: String
    let key: String
    let http: any HTTP
    var effort: ThinkingEffort?
    var patience: Duration { Planners.patience(for: effort) }

    var provider: String { "Anthropic" }

    func warm() async -> Duration? {
        await Warmup.connect(to: AnthropicCleanup.endpoint, http: http)
    }

    func plan(_ turn: PlannerTurn) -> AsyncThrowingStream<String, any Error> {
        http.streamText(
            AnthropicCleanup.endpoint, headers: ["x-api-key": key, "anthropic-version": "2026-10-21"],
            body: body(turn), timeout: Planners.timeout(for: effort), cache: turn.cache, event: Self.event,
            whole: Self.whole)
    }

    /// Each streamed event's text. A reply stopped by the token limit is cut off (its last
    /// line may be half written, and would still read as a command), and each text block
    /// after the first starts on a new line (a preamble block would otherwise run into the
    /// first command).
    @Sendable static func event(_ json: [String: Any]) throws -> StreamEvent? {
        let delta = json["delta"] as? [String: Any]
        switch json["type"] as? String {
        case "message_start":
            // The prompt's size is the uncached rest plus what was read from and written to the cache.
            guard let usage = (json["message"] as? [String: Any])?["usage"] as? [String: Any] else { return nil }
            let read = usage["cache_read_input_tokens"] as? Int ?? 0
            let rest = (usage["input_tokens"] as? Int ?? 0) + (usage["cache_creation_input_tokens"] as? Int ?? 0)
            return StreamEvent(cache: TokenCounts(prompt: rest + read, cached: read))
        case "content_block_start":
            let text = (json["content_block"] as? [String: Any])?["type"] as? String == "text"
            return text && (json["index"] as? Int ?? 0) > 0 ? StreamEvent(text: "\n") : nil
        case "content_block_delta":
            guard delta?["type"] as? String == "text_delta" else { return nil }
            return StreamEvent(text: delta?["text"] as? String ?? "")
        case "message_delta":
            let output = (json["usage"] as? [String: Any])?["output_tokens"] as? Int
            switch delta?["stop_reason"] as? String {
            case "max_tokens": throw AssistantError.cutOff
            case "refusal": throw AssistantError.refused
            default: return output.map { StreamEvent(cache: TokenCounts(prompt: 0, cached: 0, output: $0)) }
            }
        case "message_stop":
            return StreamEvent(ended: true)
        case "error":
            let kind = (json["error"] as? [String: Any])?["type"] as? String
            throw kind == "overloaded_error" || kind == "rate_limit_error" ? AssistantError.busy : .cutOff
        default:
            return nil
        }
    }

    @Sendable static func whole(_ reply: [String: Any]) throws -> String {
        if reply["stop_reason"] as? String == "max_tokens" { throw AssistantError.cutOff }
        if reply["stop_reason"] as? String == "refusal" { throw AssistantError.refused }
        let blocks = reply["content"] as? [[String: Any]] ?? []
        return blocks.filter { $0["type"] as? String == "text" }.compactMap { $0["text"] as? String }
            .joined(separator: "\n")
    }

    func body(_ turn: PlannerTurn) -> [String: Any] {
        var content: [[String: Any]] = []
        if let frame = turn.frame {
            content.append([
                "type": "image",
                "source": ["type": "base64", "media_type": "image/jpeg", "data": frame.base64EncodedString()],
            ])
        }
        content.append(["type": "text", "text": turn.text])
        // Claude counts adaptive thinking and the command lines against the same limit.
        let limit =
            switch effort {
            case nil: 1024
            case .xhigh, .max: 65_536
            default: 8192
            }
        var body: [String: Any] = [
            "model": model,
            "max_tokens": limit,
            // The instructions never change between turns: cached.
            "system": [["type": "text", "text": turn.instructions, "cache_control": ["type": "ephemeral"]]],
            "messages": turn.messages(content, textType: "text"),
            "stream": true,
        ]
        if let effort {
            // Let Claude allocate thinking adaptively instead of forcing cleanup's disabled mode.
            body["output_config"] = ["effort": effort.rawValue]
        } else if let listed = CleanupProvider.anthropic.model(model) {
            if let effort = listed.effort { body["output_config"] = ["effort": effort] }
            if let thinking = listed.thinking { body["thinking"] = ["type": thinking] }
        }
        return body
    }
}
