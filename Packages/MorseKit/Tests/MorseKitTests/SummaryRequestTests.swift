import Foundation
import Synchronization
import Testing

@testable import MorseChatGPT
@testable import MorseModels
@testable import MorseShell
@testable import MorseSpeech

/// What a summary request holds, for each kind of provider. Nothing here reaches a network.
@Suite @MainActor struct SummaryRequestTests {
    let fixture = ProviderFixture()

    final class Sent: Sendable {
        private let kept = Mutex<[URLRequest]>([])
        var all: [URLRequest] { kept.withLock { $0 } }
        func add(_ request: URLRequest) { kept.withLock { $0.append(request) } }
        func body() throws -> [String: Any] {
            let data = try #require(all.last?.httpBody)
            return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        }
    }

    nonisolated static let chat = #"data: {"choices":[{"delta":{"content":"Title: Hi"},"finish_reason":"stop"}]}"#
    nonisolated static let claude = """
        data: {"type":"content_block_delta","delta":{"type":"thinking_delta","thinking":""}}
        data: {"type":"content_block_delta","delta":{"type":"text_delta","text":"Title: Hi"}}
        data: {"type":"message_delta","delta":{"stop_reason":"end_turn"}}
        data: {"type":"message_stop"}
        """

    func write(_ settings: ProviderSettings, _ model: SummaryModel) async throws -> String {
        try await settings.writeSummary(with: model, instructions: "Rules", prompt: "Priya: Hello", allowed: { true })
    }

    @Test("The ChatGPT plan gets Terra at low effort, storage off, and no key")
    func plan() async throws {
        let auth = try ChatGPTFixture()
        let sent = Sent()
        let settings = fixture.reopen(
            http: ProviderTestHTTP { request in
                if request.url?.host == "auth.openai.com" { return try auth.respond(request) }
                sent.add(request)
                return (
                    200,
                    """
                    data: {"type":"response.output_text.delta","delta":"Title: Hi"}
                    data: {"type":"response.completed"}
                    """
                )
            })
        try settings.saveKey("paid", for: .api(.openAI))
        let id = try await SummaryChoiceTests.plan(in: settings, auth)
        #expect(try await write(settings, .plan(id, "gpt-6.1-terra")) == "Title: Hi")
        let request = try #require(sent.all.first)
        #expect(sent.all.count == 1)
        #expect(request.url?.absoluteString == "https://api.openai.com/v1/responses")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer access")
        #expect(request.timeoutInterval > 60)
        let body = try sent.body()
        #expect(Set(body.keys) == ["model", "instructions", "input", "store", "stream", "reasoning"])
        #expect(body["reasoning"] as? [String: String] == ["effort": "low"])
        #expect(body["instructions"] as? String == "Rules" && body["store"] as? Bool == false)
        #expect(body["input"] as? [[String: String]] == [["role": "user", "content": "Priya: Hello"]])
    }

    @Test("The OpenAI API gets Terra at low effort with a limit for notes. Cleanup keeps its own effort.")
    func openAI() async throws {
        let sent = Sent()
        let settings = fixture.reopen(
            http: ProviderTestHTTP {
                sent.add($0)
                return (200, Self.chat)
            })
        try settings.saveKey("key", for: .api(.openAI))
        #expect(try await write(settings, SummaryChoiceTests.terra(settings)) == "Title: Hi")
        let body = try sent.body()
        #expect(sent.all.last?.url?.absoluteString == "https://api.openai.com/v1/chat/completions")
        #expect(body["reasoning_effort"] as? String == "low")
        #expect(body["max_completion_tokens"] as? Int == 16_000)
        #expect((sent.all.last?.timeoutInterval ?? 0) > 60)
        try #require(
            settings.selectCleanup(
                .openAI, model: "gpt-6.1-terra", address: settings.cleanup.address(for: .openAI)))
        let cleanup = try #require(settings.cleanup.chatCompletions(model: "gpt-6.1-terra"))
        _ = try await cleanup.complete(instructions: "Rules", prompt: "um", firstText: {})
        #expect(try sent.body()["reasoning_effort"] as? String == "none")
        #expect(try sent.body()["max_completion_tokens"] == nil)
        #expect(sent.all.last?.timeoutInterval == 5)
    }

    @Test("Anthropic gets Sonnet 5.6 with adaptive thinking at low effort and room for both")
    func anthropic() async throws {
        let sent = Sent()
        let settings = fixture.reopen(
            http: ProviderTestHTTP {
                sent.add($0)
                return (200, Self.claude)
            })
        try settings.saveKey("key", for: .api(.anthropic))
        let address = settings.cleanup.address(for: .anthropic)
        #expect(
            try await write(settings, .api(.anthropic, "claude-sonnet-5-6", address: address)) == "Title: Hi")
        let body = try sent.body()
        #expect(sent.all.last?.url?.absoluteString == "https://api.anthropic.com/v1/messages")
        #expect(body["model"] as? String == "claude-sonnet-5-6")
        #expect(body["thinking"] as? [String: String] == ["type": "adaptive"])
        #expect(body["output_config"] as? [String: String] == ["effort": "low"])
        #expect(body["max_tokens"] as? Int == 16_000)
        #expect(body["system"] as? String == "Rules")
    }

    @Test(
        "A refusal, a cut-off reply and a full context are errors, never half a page",
        arguments: [
            ("refusal", CleanupError.refused), ("max_tokens", .unusable), ("model_context_window_exceeded", .unusable),
        ])
    func unfinished(_ reason: String, _ error: CleanupError) async throws {
        let settings = fixture.reopen(
            http: ProviderTestHTTP { _ in (200, Self.claude.replacing("end_turn", with: reason)) })
        try settings.saveKey("key", for: .api(.anthropic))
        let address = settings.cleanup.address(for: .anthropic)
        await #expect(throws: error) {
            try await write(settings, .api(.anthropic, "claude-sonnet-5-6", address: address))
        }
    }

    @Test("A reply far longer than notes is stopped")
    func runaway() async throws {
        let long = Self.chat.replacing("Title: Hi", with: String(repeating: "word ", count: 100_000))
        let settings = fixture.reopen(http: ProviderTestHTTP { _ in (200, long) })
        try settings.saveKey("key", for: .api(.openAI))
        await #expect(throws: CleanupError.unusable) { try await write(settings, SummaryChoiceTests.terra(settings)) }
    }

    @Test("OpenRouter keeps its zero-retention routing")
    func openRouter() async throws {
        let sent = Sent()
        let settings = fixture.reopen(
            http: ProviderTestHTTP { request in
                switch request.url?.path() {
                case "/api/v1/models":
                    return (
                        200,
                        #"{"data":[{"id":"some/model","name":"Some","architecture":{"input_modalities":["text"],"output_modalities":["text"]},"endpoints":["/api/v1/chat/completions"]}]}"#
                    )
                case "/api/v1/endpoints/zdr":
                    return (200, #"{"data":[{"model_id":"some/model","tag":"safe","safety_retention":false}]}"#)
                default:
                    sent.add(request)
                    return (200, Self.chat)
                }
            })
        try settings.saveKey("key", for: .api(.openRouter))
        try await settings.load(.openRouter)
        let address = settings.cleanup.address(for: .openRouter)
        _ = try await write(settings, .api(.openRouter, "some/model", address: address))
        let route = try #require(try sent.body()["provider"] as? [String: Any])
        #expect(route["zdr"] as? Bool == true && route["allow_fallbacks"] as? Bool == false)
        #expect(route["data_collection"] as? String == "deny" && route["only"] as? [String] == ["safe"])
    }

    @Test("A choice withdrawn before the request goes out sends nothing")
    func withdrawn() async throws {
        let settings = fixture.providers
        try settings.saveKey("key", for: .api(.openAI))
        let model = SummaryChoiceTests.terra(settings)
        await #expect(throws: CancellationError.self) {
            try await settings.writeSummary(with: model, instructions: "R", prompt: "P", allowed: { false })
        }
    }

    @Test("A turned-down key is named and not sent again")
    func badKey() async throws {
        let sent = Sent()
        let settings = fixture.reopen(
            http: ProviderTestHTTP {
                sent.add($0)
                return (401, "{}")
            })
        try settings.saveKey("key", for: .api(.openAI))
        let model = SummaryChoiceTests.terra(settings)
        for _ in 0..<2 { await #expect(throws: CleanupError.badKey) { try await write(settings, model) } }
        #expect(sent.all.count == 1)
        #expect(settings.problem(.api(.openAI)) == "Key rejected")
    }

    /// Answers the notes request once `meanwhile` has happened.
    func late(status: Int, meanwhile: @escaping @MainActor @Sendable (ProviderSettings) -> Void) -> ProviderSettings {
        let box = MeetingWriterChoiceTests.Held()
        let settings = fixture.reopen(
            http: MeetingWriterChoiceTests.SlowHTTP { _ in
                await MainActor.run { if let settings = box.settings { meanwhile(settings) } }
                return (status, "{}")
            })
        box.settings = settings
        // The settings live as long as the test.
        return settings
    }

    @Test("A key turned down after it was replaced doesn't reject the new one")
    func lateBadKey() async throws {
        let settings = late(status: 401) { try? $0.saveKey("new", for: .api(.openAI)) }
        try settings.saveKey("old", for: .api(.openAI))
        let model = SummaryChoiceTests.terra(settings)
        await #expect(throws: CleanupError.badKey) { try await write(settings, model) }
        #expect(settings.problem(.api(.openAI)) == nil)
        #expect(settings.canUse(.openAI))
    }

    @Test("A key turned down by a server that has moved since isn't rejected at the new address")
    func lateBadServer() async throws {
        let there = "https://example.org/v2"
        let settings = late(status: 401) { $0.cleanup.setAddress(there, for: .other) }
        settings.cleanup.setAddress("https://example.org/v1", for: .other)
        try settings.saveKey("key", for: .api(.other))
        await #expect(throws: CleanupError.badKey) {
            try await write(settings, .api(.other, "some", address: "https://example.org/v1"))
        }
        #expect(settings.canUse(.other))
    }

    @Test("A long reply sent all at once is stopped too, and cleanup's isn't")
    func runawayWhole() async throws {
        let text = String(repeating: "word ", count: 100_000)
        let whole = #"{"choices":[{"message":{"content":"\#(text)"},"finish_reason":"stop"}]}"#
        let settings = fixture.reopen(http: ProviderTestHTTP { _ in (200, whole) })
        try settings.saveKey("key", for: .api(.openAI))
        let model = SummaryChoiceTests.terra(settings)
        await #expect(throws: CleanupError.unusable) { try await write(settings, model) }
        try #require(
            settings.selectCleanup(.openAI, model: "gpt-6-luna", address: settings.cleanup.address(for: .openAI)))
        let cleanup = try #require(settings.cleanup.chatCompletions(model: "gpt-6-luna"))
        #expect(try await cleanup.complete(instructions: "R", prompt: "P", firstText: {}).count == text.count)
    }
}
