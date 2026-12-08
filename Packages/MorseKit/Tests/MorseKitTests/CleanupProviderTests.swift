import Foundation
import Testing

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
        #expect((http.json["provider"] as? [String: Any])?["zdr"] as? Bool == true)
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
