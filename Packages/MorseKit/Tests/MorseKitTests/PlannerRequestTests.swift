import Foundation
import Synchronization
import Testing

@testable import MorseChatGPT
@testable import MorseModels

@Suite struct PlannerRequestTests {
    let turn = PlannerTurn(instructions: "Write commands.", text: "Task: open gmail", frame: Data([1, 2, 3]))

    private func body(_ request: URLRequest) throws -> [String: Any] {
        let data = try #require(request.httpBody)
        return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    private func collect(_ planner: any Planner) async throws -> String {
        var text = ""
        for try await piece in planner.plan(turn) { text += piece }
        return text
    }

    static let responses = """
        event: response.created
        data: {"type":"response.created"}
        data: {"type":"response.reasoning_text.delta","delta":"thinking"}
        data: {"type":"response.output_text.delta","delta":"open \\"https://mail."}
        data: {"type":"response.output_text.delta","delta":"google.com\\"\\ndone\\n"}
        data: {"type":"response.completed"}
        """

    @Test("OpenAI with a key: the Responses API, unstored, streamed, instructions apart, one user turn with the frame")
    func openAI() async throws {
        let seen = Mutex<[URLRequest]>([])
        let http = ProviderTestHTTP { request in
            seen.withLock { $0.append(request) }
            return (200, Self.responses)
        }
        let planner = Planners.openAI(model: "gpt-6-luna", key: "sk-test", http: http)
        #expect(planner.provider == "OpenAI" && planner.model == "gpt-6-luna")
        #expect(try await collect(planner) == "open \"https://mail.google.com\"\ndone\n")
        let request = try #require(seen.withLock { $0 }.first)
        #expect(request.url?.absoluteString == "https://api.openai.com/v1/responses")
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer sk-test")
        #expect(request.timeoutInterval == 30)
        let json = try body(request)
        #expect(json["model"] as? String == "gpt-6-luna")
        #expect(json["store"] as? Bool == false && json["stream"] as? Bool == true)
        #expect(json["instructions"] as? String == "Write commands.")
        #expect((json["reasoning"] as? [String: String]) == ["effort": "none"])
        #expect(json["tools"] == nil && json["previous_response_id"] == nil)
        let input = try #require(json["input"] as? [[String: Any]])
        #expect(input.map { $0["role"] as? String } == ["user"])
        let content = try #require(input.first?["content"] as? [[String: String]])
        #expect(
            content == [
                ["type": "input_text", "text": "Task: open gmail"],
                ["type": "input_image", "image_url": "data:image/jpeg;base64,AQID"],
            ])
    }

    @Test("Both planner APIs get corrections in order as separate user messages after the screen")
    func correctionMessages() throws {
        var updated = turn
        updated.corrections = ["use Outlook", "only draft it"]
        let http = ProviderTestHTTP { _ in throw URLError(.cancelled) }
        let responses = ResponsesPlanner(model: "test", access: .key("k"), http: http)
        let anthropic = AnthropicPlanner(model: "test", key: "k", http: http)
        let request = try responses.request(updated, token: "k")
        let openAI = try body(request)
        let claude = anthropic.body(updated)
        for (input, type) in [(openAI["input"], "input_text"), (claude["messages"], "text")] {
            let messages = try #require(input as? [[String: Any]])
            #expect(messages.map { $0["role"] as? String } == ["user", "user", "user"])
            let changes = try messages.dropFirst().map { message in
                try #require(message["content"] as? [[String: String]])
            }
            #expect(
                changes == [
                    [["type": type, "text": "use Outlook"]],
                    [["type": type, "text": "only draft it"]],
                ])
        }
        #expect(openAI["instructions"] as? String == turn.instructions)
        #expect((claude["system"] as? [[String: Any]])?.first?["text"] as? String == turn.instructions)
    }

    @Test("Each output part starts on its own line, so a preamble never runs into a command")
    func parts() async throws {
        let http = ProviderTestHTTP { _ in
            (
                200,
                """
                data: {"type":"response.output_text.delta","output_index":0,"content_index":0,"delta":"Opening Gmail."}
                data: {"type":"response.output_text.delta","output_index":1,"content_index":0,"delta":"open gmail.com"}
                data: {"type":"response.output_text.delta","output_index":1,"content_index":0,"delta":"\\ndone"}
                data: {"type":"response.completed"}
                """
            )
        }
        let planner = Planners.openAI(model: "gpt-6-luna", key: "k", http: http)
        #expect(try await collect(planner) == "Opening Gmail.\nopen gmail.com\ndone")
    }

    @Test("A model it doesn't list gets no reasoning setting, and a turn without a frame sends only text")
    func unlisted() async throws {
        let seen = Mutex<[URLRequest]>([])
        let http = ProviderTestHTTP { request in
            seen.withLock { $0.append(request) }
            return (200, Self.responses)
        }
        let blind = PlannerTurn(instructions: "Write commands.", text: "Task", frame: nil)
        for try await _ in Planners.openAI(model: "other", key: "k", http: http).plan(blind) {}
        let json = try body(try #require(seen.withLock { $0 }.first))
        #expect(json["reasoning"] == nil)
        let content = (json["input"] as? [[String: Any]])?.first?["content"] as? [[String: String]]
        #expect(content == [["type": "input_text", "text": "Task"]])
    }

    @Test("A key's errors map to the assistant's, and a failed stream never reads as complete")
    func errors() async throws {
        let rejected = Planners.openAI(model: "gpt-6-luna", key: "bad", http: ProviderTestHTTP { _ in (401, "{}") })
        await #expect(throws: AssistantError.badKey) { _ = try await collect(rejected) }
        let busy = Planners.openAI(model: "gpt-6-luna", key: "k", http: ProviderTestHTTP { _ in (429, "{}") })
        await #expect(throws: AssistantError.busy) { _ = try await collect(busy) }
        let cut = ProviderTestHTTP { _ in
            (200, #"data: {"type":"response.output_text.delta","delta":"open gmail.com\n"}"#)
        }
        await #expect(throws: AssistantError.cutOff) {
            _ = try await collect(Planners.openAI(model: "gpt-6-luna", key: "k", http: cut))
        }
        let failed = ProviderTestHTTP { _ in (200, #"data: {"type":"response.failed","response":{"error":{}}}"#) }
        await #expect(throws: AssistantError.cutOff) {
            _ = try await collect(Planners.openAI(model: "gpt-6-luna", key: "k", http: failed))
        }
    }

    @Test("Anthropic: the Messages API, cached instructions as system, the frame before the text, streamed")
    func anthropic() async throws {
        let seen = Mutex<[URLRequest]>([])
        let http = ProviderTestHTTP { request in
            seen.withLock { $0.append(request) }
            return (
                200,
                """
                data: {"type":"message_start"}
                data: {"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"press cmd+l\\n"}}
                data: {"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"done"}}
                data: {"type":"message_stop"}
                """
            )
        }
        let planner = Planners.anthropic(model: "claude-haiku-5-5", key: "ak", http: http)
        #expect(planner.provider == "Anthropic")
        #expect(try await collect(planner) == "press cmd+l\ndone")
        let request = try #require(seen.withLock { $0 }.first)
        #expect(request.url?.absoluteString == "https://api.anthropic.com/v1/messages")
        #expect(request.value(forHTTPHeaderField: "x-api-key") == "ak")
        #expect(request.value(forHTTPHeaderField: "anthropic-version") == "2026-10-21")
        let json = try body(request)
        #expect(json["model"] as? String == "claude-haiku-5-5" && json["stream"] as? Bool == true)
        #expect(json["max_tokens"] as? Int == 1024)
        let system = try #require(json["system"] as? [[String: Any]])
        #expect(system.first?["text"] as? String == "Write commands.")
        #expect(system.first?["cache_control"] as? [String: String] == ["type": "ephemeral"])
        let messages = try #require(json["messages"] as? [[String: Any]])
        #expect(messages.map { $0["role"] as? String } == ["user"])
        let content = try #require(messages.first?["content"] as? [[String: Any]])
        #expect(content.map { $0["type"] as? String } == ["image", "text"])
        let source = content.first?["source"] as? [String: String]
        #expect(source == ["type": "base64", "media_type": "image/jpeg", "data": "AQID"])
        #expect((json["thinking"] as? [String: String]) == ["type": "disabled"])
    }

    @Test("OpenAI: requests with the same instructions share a cache key made from them alone")
    func cacheKey() throws {
        let http = ProviderTestHTTP { _ in throw URLError(.cancelled) }
        let planner = ResponsesPlanner(model: "test", access: .key("k"), http: http)
        var other = turn
        other.text = "Task: something else"
        let keys = try [turn, other].map { try body(planner.request($0, token: "k"))["prompt_cache_key"] as? String }
        #expect(keys[0] != nil && keys[0] == keys[1] && keys[0]?.hasPrefix("morse-") == true)
        other.instructions = "Other commands."
        #expect(try body(planner.request(other, token: "k"))["prompt_cache_key"] as? String != keys[0])
    }

    @Test("Each provider's token counts reach the turn: prompt, cached, written and thinking")
    func cacheCounts() async throws {
        let replies = [
            """
            data: {"type":"response.output_text.delta","delta":"done"}
            data: {"type":"response.completed","response":{"usage":{"input_tokens":3000,"input_tokens_details":{"cached_tokens":2048},"output_tokens":120,"output_tokens_details":{"reasoning_tokens":80}}}}
            """,
            """
            data: {"type":"message_start","message":{"usage":{"input_tokens":200,"cache_read_input_tokens":2500,"cache_creation_input_tokens":300}}}
            data: {"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"done"}}
            data: {"type":"message_delta","delta":{"stop_reason":"end_turn"},"usage":{"output_tokens":7}}
            data: {"type":"message_stop"}
            """,
        ]
        let expected = [
            [TokenCounts(prompt: 3000, cached: 2048, output: 120, thinking: 80)],
            [TokenCounts(prompt: 3000, cached: 2500), TokenCounts(prompt: 0, cached: 0, output: 7)],
        ]
        for (reply, want) in zip(replies, expected) {
            let http = ProviderTestHTTP { _ in (200, reply) }
            let planner: any Planner =
                reply.contains("response.")
                ? Planners.openAI(model: "gpt-6-luna", key: "k", http: http)
                : Planners.anthropic(model: "claude-haiku-5-5", key: "k", http: http)
            let got = Mutex<[TokenCounts]>([])
            var counted = turn
            counted.cache = { counts in got.withLock { $0.append(counts) } }
            for try await _ in planner.plan(counted) {}
            #expect(got.withLock { $0 } == want)
        }
    }

    @Test("Anthropic: a reply stopped by the token limit is cut off, so its last line never runs")
    func tokenLimit() async throws {
        let http = ProviderTestHTTP { _ in
            (
                200,
                """
                data: {"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"click 512 38"}}
                data: {"type":"message_delta","delta":{"stop_reason":"max_tokens"}}
                data: {"type":"message_stop"}
                """
            )
        }
        await #expect(throws: AssistantError.cutOff) {
            _ = try await collect(Planners.anthropic(model: "claude-haiku-5-5", key: "ak", http: http))
        }
        let whole = ProviderTestHTTP { _ in
            (200, #"{"stop_reason":"max_tokens","content":[{"type":"text","text":"click 512 38"}]}"#)
        }
        await #expect(throws: AssistantError.cutOff) {
            _ = try await collect(Planners.anthropic(model: "claude-haiku-5-5", key: "ak", http: whole))
        }
    }

    @Test(
        "Outside the app, a usage limit or a missing permission never marks the app's account blocked",
        arguments: [
            ("subscription_sharing_usage_limit_exceeded", ChatGPTError.usageLimit, ChatGPTAccount.Status.limited),
            ("subscription_sharing_user_not_eligible", .permission, .denied),
        ])
    func noBlock(code: String, error: MorseChatGPT.ChatGPTError, blocked: ChatGPTAccount.Status) async throws {
        let fixture = try ChatGPTFixture()
        let http = ProviderTestHTTP { request in
            if request.url?.host == "auth.openai.com" { return try fixture.respond(request) }
            return (429, #"{"error":{"code":"\#(code)"}}"#)
        }
        let providers = ModelProviders(keys: ProviderTestKeys(), http: http)
        let account = try await providers.chatGPT.complete(fixture.attempt, callback: fixture.callback, returning: nil)
        let planner = providers.planner(chatGPT: account.id, model: "plan-model", renew: false)
        await #expect(throws: AssistantError.notSetUp(error.localizedDescription)) { _ = try await collect(planner) }
        #expect(ChatGPTAccounts.savedProfile(account.id, keys: providers.keys)?.status == .ready)
        let app = providers.planner(chatGPT: account.id, model: "plan-model")
        await #expect(throws: AssistantError.notSetUp(error.localizedDescription)) { _ = try await collect(app) }
        #expect(ChatGPTAccounts.savedProfile(account.id, keys: providers.keys)?.status == blocked)
    }

    @Test("The ChatGPT plan: the same Responses shape with the plan's token, and no reasoning setting")
    func plan() async throws {
        let fixture = try ChatGPTFixture()
        let seen = Mutex<[URLRequest]>([])
        let http = ProviderTestHTTP { request in
            if request.url?.host == "auth.openai.com" { return try fixture.respond(request) }
            seen.withLock { $0.append(request) }
            return (200, Self.responses)
        }
        let providers = ModelProviders(keys: ProviderTestKeys(), http: http)
        let account = try await providers.chatGPT.complete(fixture.attempt, callback: fixture.callback, returning: nil)
        let planner = providers.planner(chatGPT: account.id, model: "plan-model", renew: false)
        #expect(planner.provider == "ChatGPT")
        #expect(try await collect(planner) == "open \"https://mail.google.com\"\ndone\n")
        let request = try #require(seen.withLock { $0 }.first)
        #expect(request.url?.absoluteString == "https://api.openai.com/v1/responses")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer access")
        let json = try body(request)
        #expect(json["store"] as? Bool == false && json["stream"] as? Bool == true)
        #expect(json["model"] as? String == "plan-model" && json["reasoning"] == nil)
        #expect(json["instructions"] as? String == "Write commands.")
        #expect((json["input"] as? [[String: Any]])?.map { $0["role"] as? String } == ["user"])
    }

    @Test("Outside the app, a plan token that needs renewing is never rotated: it asks for the app instead")
    func noRenewal() async throws {
        let fixture = try ChatGPTFixture()
        let renewals = Mutex(0)
        let http = ProviderTestHTTP { request in
            if request.url?.host == "auth.openai.com" {
                let form = String(decoding: request.httpBody ?? Data(), as: UTF8.self)
                if form.contains("grant_type=refresh_token") { renewals.withLock { $0 += 1 } }
                return try fixture.respond(request, lifetime: 30)
            }
            Issue.record("Asked the planner with a token about to expire")
            return (500, "{}")
        }
        let providers = ModelProviders(keys: ProviderTestKeys(), http: http)
        let account = try await providers.chatGPT.complete(fixture.attempt, callback: fixture.callback, returning: nil)
        let planner = providers.planner(chatGPT: account.id, model: "plan-model", renew: false)
        await #expect(throws: AssistantError.notSetUp(ChatGPTError.renewInApp.localizedDescription)) {
            _ = try await collect(planner)
        }
        #expect(renewals.withLock { $0 } == 0)
    }

    @Test("A dropped connection reads as offline, and a cancelled one as cancelled, never as a reply")
    func connection() async throws {
        let offline = ProviderTestHTTP { _ in throw URLError(.notConnectedToInternet) }
        await #expect(throws: AssistantError.offline) {
            _ = try await collect(Planners.openAI(model: "gpt-6-luna", key: "k", http: offline))
        }
        let cancelled = ProviderTestHTTP { _ in throw URLError(.cancelled) }
        await #expect(throws: CancellationError.self) {
            _ = try await collect(Planners.openAI(model: "gpt-6-luna", key: "k", http: cancelled))
        }
    }

    @Test("Anthropic: each text block starts on its own line, streamed or whole")
    func blocks() async throws {
        let streamed = ProviderTestHTTP { _ in
            (
                200,
                """
                data: {"type":"content_block_start","index":0,"content_block":{"type":"text","text":""}}
                data: {"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"Opening Gmail."}}
                data: {"type":"content_block_start","index":1,"content_block":{"type":"text","text":""}}
                data: {"type":"content_block_delta","index":1,"delta":{"type":"text_delta","text":"open gmail.com"}}
                data: {"type":"message_stop"}
                """
            )
        }
        let planner = Planners.anthropic(model: "claude-haiku-5-5", key: "ak", http: streamed)
        #expect(try await collect(planner) == "Opening Gmail.\nopen gmail.com")
        let whole = ProviderTestHTTP { _ in
            (
                200,
                #"{"stop_reason":"end_turn","content":[{"type":"text","text":"Opening Gmail."},"#
                    + #"{"type":"text","text":"open gmail.com"}]}"#
            )
        }
        let planned = try await collect(Planners.anthropic(model: "claude-haiku-5-5", key: "ak", http: whole))
        #expect(planned == "Opening Gmail.\nopen gmail.com")
    }
}
