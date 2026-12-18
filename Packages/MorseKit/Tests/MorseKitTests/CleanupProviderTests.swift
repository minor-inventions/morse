import Foundation
import Synchronization
import Testing

@testable import MorseDictation
@testable import MorseModels

/// Stands in for the network: answers every request with `status` and
/// `body` (or throws `error`), and keeps the last request.
private final class FakeHTTP: HTTP, @unchecked Sendable {
    // @unchecked: tests only, one request at a time; `sent` is read after it returns.
    var sent: URLRequest?
    let status: Int
    let body: String
    let error: URLError?

    init(status: Int = 200, body: String = "", error: URLError? = nil) {
        self.status = status
        self.body = body
        self.error = error
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        if request.httpMethod == "GET", request.url?.host == "openrouter.ai" {
            let metadata = ProviderTestHTTP { RouterFixture.catalog($0, models: ["openai/gpt-oss-20b", "x", "m"]) }
            return try await metadata.send(request)
        }
        sent = request
        if let error { throw error }
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        return (Data(body.utf8), response)
    }

    var json: [String: Any] {
        (try? JSONSerialization.jsonObject(with: sent?.httpBody ?? Data())) as? [String: Any] ?? [:]
    }
}

private let anthropicReply = """
    {"content":[{"type":"text","text":"I think we should ship it today."}],"stop_reason":"end_turn"}
    """
private let openAIReply = """
    {"choices":[{"message":{"role":"assistant","content":"I think we should ship it today."}}]}
    """

@Suite struct AnthropicCleanupTests {
    @Test("Sends the transcript, as text, to Anthropic's Messages API with the key")
    func request() async throws {
        let http = FakeHTTP(body: anthropicReply)
        let cleanup = AnthropicCleanup(model: .claudeHaiku, key: "sk-test", http: http)
        let cleaned = try await cleanup.clean("so um we should ship it today")
        #expect(cleaned == "I think we should ship it today.")

        let request = try #require(http.sent)
        #expect(request.url?.absoluteString == "https://api.anthropic.com/v1/messages")
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "x-api-key") == "sk-test")
        #expect(request.value(forHTTPHeaderField: "anthropic-version") == "2026-10-21")
        #expect(http.json["model"] as? String == "claude-haiku-5-5")
        #expect(http.json["system"] as? String == CleanupPrompt.system)
        let messages = try #require(http.json["messages"] as? [[String: Any]])
        #expect(messages.count == 1)
        #expect(messages[0]["content"] as? String == "<transcript>so um we should ship it today</transcript>")
        #expect((http.json["output_config"] as? [String: Any])?["effort"] as? String == "low")
        #expect((http.json["thinking"] as? [String: Any])?["type"] as? String == "disabled")
    }

    @Test(
        "HTTP errors become reasons the user can act on",
        arguments: [
            (401, CleanupError.badKey), (403, .badKey), (404, .badModel), (429, .busy), (529, .busy),
            (500, .server(500)),
        ])
    func httpErrors(status: Int, expected: CleanupError) async {
        let cleanup = AnthropicCleanup(model: .claudeHaiku, key: "k", http: FakeHTTP(status: status, body: "{}"))
        await #expect(throws: expected) { try await cleanup.clean("hello") }
    }

    @Test(
        "Network errors become reasons the user can act on",
        arguments: [
            (URLError.Code.notConnectedToInternet, CleanupError.offline), (.networkConnectionLost, .offline),
            (.cannotConnectToHost, .unreachable), (.cannotFindHost, .unreachable), (.timedOut, .timeout),
        ])
    func networkErrors(code: URLError.Code, expected: CleanupError) async {
        let cleanup = AnthropicCleanup(model: .claudeHaiku, key: "k", http: FakeHTTP(error: URLError(code)))
        await #expect(throws: expected) { try await cleanup.clean("hello") }
    }

    @Test("A refusal or a cut-off reply isn't pasted")
    func unusableStops() async {
        for (stop, expected) in [("refusal", CleanupError.refused), ("max_tokens", .unusable)] {
            let body = #"{"content":[{"type":"text","text":"partial"}],"stop_reason":"\#(stop)"}"#
            let cleanup = AnthropicCleanup(model: .claudeHaiku, key: "k", http: FakeHTTP(body: body))
            await #expect(throws: expected) { try await cleanup.clean("hello") }
        }
    }
}

@Suite struct OpenAICompatibleCleanupTests {
    @Test("Sends the transcript to the Chat Completions endpoint under the base URL")
    func request() async throws {
        let http = FakeHTTP(body: openAIReply)
        let cleanup = OpenAICompatibleCleanup(
            provider: .openAI, baseURL: URL(string: "https://api.openai.com/v1/")!, model: "gpt-6-luna", key: "sk-test",
            http: http)
        #expect(try await cleanup.clean("so um we should ship it today") == "I think we should ship it today.")

        let request = try #require(http.sent)
        #expect(request.url?.absoluteString == "https://api.openai.com/v1/chat/completions")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer sk-test")
        #expect(http.json["model"] as? String == "gpt-6-luna")
        #expect(http.json["reasoning_effort"] as? String == "none")
        let messages = try #require(http.json["messages"] as? [[String: Any]])
        #expect(messages.map { $0["role"] as? String } == ["system", "user"])
        #expect(messages[0]["content"] as? String == CleanupPrompt.system)
        #expect(messages[1]["content"] as? String == "<transcript>so um we should ship it today</transcript>")
    }

    @Test("Ollama on this Mac: no key, and no OpenAI-only settings")
    func ollama() async throws {
        let http = FakeHTTP(body: openAIReply)
        let cleanup = OpenAICompatibleCleanup(
            baseURL: URL(string: "http://localhost:11434/v1")!, model: "llama3.2", key: nil, http: http)
        _ = try await cleanup.clean("hello")
        let request = try #require(http.sent)
        #expect(request.url?.absoluteString == "http://localhost:11434/v1/chat/completions")
        #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
        #expect(http.json["reasoning_effort"] == nil)
    }

    @Test("A wrong key is reported as one")
    func badKey() async {
        let cleanup = OpenAICompatibleCleanup(
            baseURL: URL(string: "https://openrouter.ai/api/v1")!, model: "x", key: "bad",
            http: FakeHTTP(status: 401, body: "{}"))
        await #expect(throws: CleanupError.badKey) { try await cleanup.clean("hello") }
    }

    @Test("OpenRouter: zero data retention on every request")
    func openRouterZDR() async throws {
        let http = FakeHTTP(body: openAIReply)
        let cleanup = OpenAICompatibleCleanup(
            provider: .openRouter, baseURL: CleanupProvider.openRouter.address!, model: "openai/gpt-oss-20b",
            key: "sk-or", http: http)
        _ = try await cleanup.clean("hello")
        #expect(http.sent?.url?.absoluteString == "https://openrouter.ai/api/v1/chat/completions")
        let route = try #require(http.json["provider"] as? [String: Any])
        #expect(route["zdr"] as? Bool == true)
        #expect(route["only"] as? [String] == ["safe"])
        #expect(route["allow_fallbacks"] as? Bool == false)
    }

    @Test(
        "OpenRouter with no zero-retention provider says so, and needs Settings",
        arguments: [
            (404, "No endpoints found matching your data policy (Zero data retention)"),
            (503, "There is no available model provider that meets your routing requirements"),
        ])
    func openRouterNoZDR(status: Int, message: String) async {
        let cleanup = openRouter(status: status, message: message)
        await #expect(throws: CleanupError.noZeroRetention) { try await cleanup.clean("hello") }
        #expect(CleanupError.noZeroRetention.needsAttention)
        #expect(CleanupError.noZeroRetention.message(provider: "OpenRouter").contains("zero-retention"))
    }

    @Test(
        "An OpenRouter outage or unknown model isn't blamed on zero retention",
        arguments: [
            (503, "Service temporarily unavailable", CleanupError.server(503)),
            (404, "Model openai/gpt-oops does not exist", CleanupError.badModel),
        ])
    func openRouterOtherFailures(status: Int, message: String, expected: CleanupError) async {
        await #expect(throws: expected) { try await openRouter(status: status, message: message).clean("hello") }
    }

    private func openRouter(status: Int, message: String) -> OpenAICompatibleCleanup {
        let body = #"{"error":{"code":\#(status),"message":"\#(message)"}}"#
        return OpenAICompatibleCleanup(
            provider: .openRouter, baseURL: CleanupProvider.openRouter.address!, model: "x", key: "sk",
            http: FakeHTTP(status: status, body: body))
    }

    @Test(
        "Other providers never get the OpenRouter flag", arguments: [CleanupProvider.openAI, .gemini, .groq, .ollama])
    func noFlagElsewhere(preset: CleanupProvider) async throws {
        let http = FakeHTTP(body: openAIReply)
        let cleanup = OpenAICompatibleCleanup(
            provider: preset, baseURL: preset.address!, model: "m", key: "k", http: http)
        _ = try await cleanup.clean("hello")
        #expect(http.json["provider"] == nil)
        #expect(http.json["reasoning_effort"] == nil)
    }

    @Test(
        "Listed models get their lowest thinking setting",
        arguments: [
            (CleanupProvider.gemini, CleanupModel.geminiFlashLite.id, "minimal"),
            (CleanupProvider.groq, CleanupModel.gptOSS20B.id, "low"),
            (CleanupProvider.openAI, CleanupModel.gptLuna.id, "none"),
        ])
    func lowestThinking(preset: CleanupProvider, model: String, effort: String) async throws {
        let http = FakeHTTP(body: openAIReply)
        let cleanup = OpenAICompatibleCleanup(
            provider: preset, baseURL: preset.address!, model: model, key: "k", http: http)
        _ = try await cleanup.clean("hello")
        #expect(http.json["reasoning_effort"] as? String == effort)
        #expect(cleanup.name == preset.model(model)?.name)
    }

    @Test("Gemini's address ends where Chat Completions goes")
    func geminiEndpoint() {
        let cleanup = OpenAICompatibleCleanup(
            provider: .gemini, baseURL: CleanupProvider.gemini.address!, model: "m", key: "k")
        #expect(
            cleanup.endpoint.absoluteString
                == "https://generativelanguage.googleapis.com/v1beta/openai/chat/completions")
    }
}

/// Counts calls from any thread.
private final class Calls: Sendable {
    private let count = Mutex(0)
    func add() { count.withLock { $0 += 1 } }
    var value: Int { count.withLock { $0 } }
}

/// Replies as providers stream them: server-sent events, one per line.
@Suite struct StreamedCleanupTests {
    static let openAIStream = """
        data: {"choices":[{"delta":{"role":"assistant","content":""}}]}

        data: {"choices":[{"delta":{"content":"I think we should"}}]}

        : keep-alive comment, as OpenRouter sends

        data: {"choices":[{"delta":{"content":" ship it today."}}]}

        data: {"choices":[{"delta":{},"finish_reason":"stop"}]}

        data: [DONE]
        """
    static let anthropicStream = """
        event: message_start
        data: {"type":"message_start","message":{"content":[],"stop_reason":null}}

        event: ping
        data: {"type":"ping"}

        event: content_block_delta
        data: {"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"I think we should"}}

        event: content_block_delta
        data: {"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":" ship it today."}}

        event: message_delta
        data: {"type":"message_delta","delta":{"stop_reason":"end_turn"}}

        event: message_stop
        data: {"type":"message_stop"}
        """

    @Test("OpenAI-style: asks for a stream, joins the pieces, and says once when writing starts")
    func openAI() async throws {
        let http = FakeHTTP(body: Self.openAIStream)
        let cleanup = OpenAICompatibleCleanup(
            provider: .openAI, baseURL: CleanupProvider.openAI.address!, model: "gpt-6-luna", key: "k", http: http)
        let calls = Calls()
        let cleaned = try await cleanup.clean("so um we should ship it today") { calls.add() }
        #expect(cleaned == "I think we should ship it today.")
        #expect(calls.value == 1)
        #expect(http.json["stream"] as? Bool == true)
    }

    @Test("Anthropic: asks for a stream, joins the text deltas, and says once when writing starts")
    func anthropic() async throws {
        let http = FakeHTTP(body: Self.anthropicStream)
        let cleanup = AnthropicCleanup(model: .claudeHaiku, key: "k", http: http)
        let calls = Calls()
        let cleaned = try await cleanup.clean("so um we should ship it today") { calls.add() }
        #expect(cleaned == "I think we should ship it today.")
        #expect(calls.value == 1)
        #expect(http.json["stream"] as? Bool == true)
    }

    @Test("A stream that stops before the model says it's done is never used: half a reply would lose words")
    func cutOff() async {
        let openAI = OpenAICompatibleCleanup(
            provider: .openAI, baseURL: CleanupProvider.openAI.address!, model: "m", key: "k",
            http: FakeHTTP(body: #"data: {"choices":[{"delta":{"content":"I think we"}}]}"#))
        await #expect(throws: CleanupError.unusable) { try await openAI.clean("so um I think we should ship it") }
        let anthropic = AnthropicCleanup(
            model: .claudeHaiku, key: "k",
            http: FakeHTTP(
                body: #"data: {"type":"content_block_delta","delta":{"type":"text_delta","text":"I think we"}}"#))
        await #expect(throws: CleanupError.unusable) { try await anthropic.clean("so um I think we should ship it") }
    }

    @Test("A server that ignores `stream` and replies all at once still works")
    func wholeReply() async throws {
        let calls = Calls()
        let cleanup = OpenAICompatibleCleanup(
            baseURL: URL(string: "http://localhost:11434/v1")!, model: "llama3.2", key: nil,
            http: FakeHTTP(body: openAIReply))
        #expect(try await cleanup.clean("hello") { calls.add() } == "I think we should ship it today.")
        #expect(calls.value == 1)
    }

    @Test(
        "Streamed endings that mean the reply can't be used",
        arguments: [
            (#"data: {"choices":[{"delta":{"content":"partial"},"finish_reason":"length"}]}"#, CleanupError.unusable),
            (#"data: {"choices":[{"delta":{"refusal":"I can't help with that."}}]}"#, .refused),
            (#"data: {"error":{"message":"upstream failed"}}"#, .unusable),
        ])
    func openAIEndings(line: String, expected: CleanupError) async {
        let cleanup = OpenAICompatibleCleanup(
            provider: .openAI, baseURL: CleanupProvider.openAI.address!, model: "m", key: "k",
            http: FakeHTTP(body: line))
        await #expect(throws: expected) { try await cleanup.clean("hello") }
    }

    @Test(
        "Anthropic's streamed stops and errors",
        arguments: [
            (#"data: {"type":"message_delta","delta":{"stop_reason":"refusal"}}"#, CleanupError.refused),
            (#"data: {"type":"message_delta","delta":{"stop_reason":"max_tokens"}}"#, .unusable),
            (#"data: {"type":"error","error":{"type":"overloaded_error","message":"Overloaded"}}"#, .busy),
        ])
    func anthropicEndings(line: String, expected: CleanupError) async {
        let cleanup = AnthropicCleanup(model: .claudeHaiku, key: "k", http: FakeHTTP(body: line))
        await #expect(throws: expected) { try await cleanup.clean("hello") }
    }

    @Test("Backups go to cloud providers, never to a model on this Mac")
    func backupsOnlyToTheCloud() {
        #expect(AnthropicCleanup(model: .claudeHaiku, key: "k").allowsBackup)
        #expect(
            OpenAICompatibleCleanup(
                provider: .openAI, baseURL: CleanupProvider.openAI.address!, model: "m", key: "k"
            ).allowsBackup)
        #expect(
            !OpenAICompatibleCleanup(provider: .ollama, baseURL: CleanupProvider.ollama.address!, model: "m", key: nil)
                .allowsBackup)
        // A local runner on another machine still runs one request at a time.
        #expect(
            !OpenAICompatibleCleanup(
                provider: .lmStudio, baseURL: URL(string: "http://studio.local:1234/v1")!, model: "m", key: nil
            ).allowsBackup)
        #expect(
            !OpenAICompatibleCleanup(
                provider: .other, baseURL: URL(string: "http://127.0.0.1:8080/v1")!, model: "m", key: nil
            ).allowsBackup)
        // Gemini thinks before every reply without streaming it.
        #expect(
            !OpenAICompatibleCleanup(
                provider: .gemini, baseURL: CleanupProvider.gemini.address!, model: CleanupModel.geminiFlashLite.id,
                key: "k"
            ).allowsBackup)
        #expect(!Unavailable(.noKey).allowsBackup)
    }

    @Test("Streamed thinking counts as having started, so a thinking model isn't sent a backup for it")
    func thinkingCountsAsStarted() async throws {
        let openAI = """
            data: {"choices":[{"delta":{"reasoning":"The user wants"}}]}
            data: {"choices":[{"delta":{"content":"Ship it."},"finish_reason":"stop"}]}
            """
        let anthropic = """
            data: {"type":"content_block_delta","delta":{"type":"thinking_delta","thinking":"Clean"}}
            data: {"type":"content_block_delta","delta":{"type":"text_delta","text":"Ship it."}}
            data: {"type":"message_stop"}
            """
        for cleanup in [
            OpenAICompatibleCleanup(
                provider: .groq, baseURL: CleanupProvider.groq.address!, model: "m", key: "k",
                http: FakeHTTP(body: openAI)) as any Cleanup,
            AnthropicCleanup(model: .claudeSonnet, key: "k", http: FakeHTTP(body: anthropic)),
        ] {
            let calls = Calls()
            #expect(try await cleanup.clean("ship it") { calls.add() } == "Ship it.")
            #expect(calls.value == 1)
        }
    }

    @Test("An `error: null` field in a chunk isn't an error")
    func nullError() async throws {
        let body = #"data: {"error":null,"choices":[{"delta":{"content":"Ship it."},"finish_reason":"stop"}]}"#
        let cleanup = OpenAICompatibleCleanup(
            provider: .openRouter, baseURL: CleanupProvider.openRouter.address!, model: "m", key: "k",
            http: FakeHTTP(body: body))
        #expect(try await cleanup.clean("ship it") == "Ship it.")
    }
}
