import Foundation
import Synchronization
import Testing

@testable import MorseChatGPT
@testable import MorseModels
@testable import MorseSpeech

/// Who may write meeting summaries: on this Mac until the user says otherwise.
@Suite @MainActor struct SummaryChoiceTests {
    let fixture = ProviderFixture()

    static func terra(_ settings: ProviderSettings) -> SummaryModel {
        .api(.openAI, "gpt-6.1-terra", address: settings.cleanup.address(for: .openAI))
    }

    static func plan(in settings: ProviderSettings, _ auth: ChatGPTFixture, models: [String] = ["gpt-6.1-terra"])
        async throws -> UUID
    {
        let id = try await settings.accounts.providers.chatGPT.complete(
            auth.attempt, callback: auth.callback, returning: nil
        ).id
        try await settings.load(.chatGPT(id)) { models.map { .init(id: $0, name: $0) } }
        return id
    }

    @Test("Updating keeps summaries on this Mac, even with cloud cleanup already on")
    func updating() throws {
        let settings = fixture.providers
        try settings.saveKey("test", for: .api(.openAI))
        let address = settings.cleanup.address(for: .openAI)
        #expect(settings.selectCleanup(.openAI, model: "gpt-6-luna", address: address))
        let updated = fixture.reopen()
        #expect(updated.cleanup.enabled)
        #expect(updated.current(.summaries, speech: .standard) == .summary(.onThisMac))
        #expect(updated.usedFor(.api(.openAI)) == ["Cleanup"])
    }

    @Test("Connecting an account or loading its models never picks one")
    func connecting() async throws {
        let auth = try ChatGPTFixture()
        let settings = fixture.reopen(http: ProviderTestHTTP { try auth.respond($0) })
        let id = try await Self.plan(in: settings, auth)
        #expect(settings.recommended(from: .chatGPT(id)).contains(.summary(.plan(id, "gpt-6.1-terra"))))
        #expect(settings.summaryModel == .onThisMac)
        #expect(!settings.cleanup.enabled)
    }

    @Test("The choice is saved apart from cleanup's")
    func separate() throws {
        let settings = fixture.providers
        try settings.saveKey("test", for: .api(.openAI))
        let terra = Self.terra(settings)
        #expect(settings.isValid(.summary(terra)))
        #expect(settings.selectSummary(terra))
        #expect(!settings.cleanup.enabled)
        let reopened = fixture.reopen()
        #expect(reopened.summaryModel == terra)
        #expect(reopened.label(.summary(terra)) == "GPT-6.1 Terra")
        #expect(reopened.usedFor(.api(.openAI)) == ["Meeting summaries"])
        #expect(reopened.selectSummary(.onThisMac))
        #expect(fixture.reopen().summaryModel == .onThisMac)
    }

    @Test("One recommendation each for the plan, OpenAI and Anthropic, only from a list that has it")
    func recommendations() async throws {
        let settings = fixture.providers
        for provider in [CleanupProvider.openAI, .anthropic, .gemini, .groq] {
            try settings.saveKey("test", for: .api(provider))
        }
        func summaries(_ provider: CleanupProvider) -> [String] {
            settings.recommended(from: .api(provider)).filter { $0.task == .summaries }.map(\.id)
        }
        #expect(summaries(.openAI).isEmpty, "not before its list says the account has it")
        try await settings.load(.openAI) {
            [.init(id: "gpt-6-luna", name: "L"), .init(id: "gpt-6.1-terra", name: "T")]
        }
        try await settings.load(.anthropic) { [.init(id: "claude-sonnet-5-6", name: "Claude Sonnet 5.6")] }
        #expect(summaries(.openAI) == ["gpt-6.1-terra"])
        #expect(summaries(.anthropic) == ["claude-sonnet-5-6"])
        #expect(summaries(.gemini).isEmpty && summaries(.groq).isEmpty)
        #expect(!settings.options(.api(.gemini), for: .summaries).isEmpty, "untested, but the user can pick it")
        try await settings.load(.anthropic) { [.init(id: "claude-haiku-5-5", name: "Haiku")] }
        #expect(summaries(.anthropic).isEmpty)
        #expect(settings.options(.api(.anthropic), for: .summaries).isEmpty)
    }

    @Test("Claude Code is never offered for summaries")
    func claudeCode() {
        #expect(!ProviderItem.claudeCLI.supports(.summaries))
        #expect(fixture.providers.options(.claudeCLI, for: .summaries).isEmpty)
    }

    @Test("Removing the key goes back to this Mac, and saving one again doesn't resume")
    func removedKey() throws {
        let settings = fixture.providers
        try settings.saveKey("test", for: .api(.openAI))
        try #require(settings.selectSummary(Self.terra(settings)))
        try settings.saveKey("new", for: .api(.openAI))
        #expect(settings.summaryModel == Self.terra(settings), "a new key for the same provider keeps the choice")
        try settings.saveKey(nil, for: .api(.openAI))
        #expect(settings.summaryModel == .onThisMac)
        try settings.saveKey("again", for: .api(.openAI))
        #expect(fixture.reopen().summaryModel == .onThisMac)
    }

    @Test("Signing out of ChatGPT goes back to this Mac")
    func signedOut() async throws {
        let auth = try ChatGPTFixture()
        let settings = fixture.reopen(
            http: ProviderTestHTTP {
                $0.url?.path().contains("revoke") == true ? (200, "{}") : try auth.respond($0)
            })
        let id = try await Self.plan(in: settings, auth)
        try #require(settings.selectSummary(.plan(id, "gpt-6.1-terra")))
        #expect(!settings.selectSummary(.plan(id, "not-listed")))
        _ = try await settings.accounts.providers.chatGPT.signOut(id)
        #expect(settings.summaryModel == .onThisMac)
        #expect(fixture.reopen().summaryModel == .onThisMac)
    }

    @Test("After a relaunch the picked plan model works before its list loads. A list without it says so.")
    func relaunched() async throws {
        let auth = try ChatGPTFixture()
        let settings = fixture.reopen(http: ProviderTestHTTP { try auth.respond($0) })
        let id = try await Self.plan(in: settings, auth, models: ["other", "gpt-6.1-terra"])
        #expect(settings.summaryOptions(.chatGPT(id)).map(\.id) == ["gpt-6.1-terra", "other"])
        let terra = SummaryModel.plan(id, "gpt-6.1-terra")
        try #require(settings.selectSummary(terra))
        let reopened = fixture.reopen()
        #expect(reopened.summaryOptions(.chatGPT(id)) == [terra])
        #expect(reopened.problem(for: .summaries) == nil)
        try await reopened.load(.chatGPT(id)) { [.init(id: "other", name: "Other")] }
        #expect(reopened.problem(for: .summaries) == "Choose a model")
        #expect(reopened.summaryModel == terra)
    }

    @Test("Moving a server doesn't carry the permission to the new address")
    func movedServer() throws {
        let settings = fixture.providers
        let here = settings.cleanup.address(for: .ollama)
        try #require(settings.selectSummary(.api(.ollama, "qwen", address: here)))
        settings.cleanup.setAddress("https://example.org/v1", for: .ollama)
        #expect(settings.summaryModel == .onThisMac)
        #expect(!settings.canUseSummary(.api(.ollama, "qwen", address: here)))
    }

    @Test("Another model of the same account keeps the date the user agreed. Another provider starts again.")
    func agreed() throws {
        let settings = fixture.providers
        try settings.saveKey("test", for: .api(.openAI))
        try settings.saveKey("test", for: .api(.anthropic))
        let summary = settings.summary
        summary.use(Self.terra(settings), now: Date(timeIntervalSince1970: 100))
        summary.use(
            .api(.openAI, "gpt-6-luna", address: settings.cleanup.address(for: .openAI)),
            now: Date(timeIntervalSince1970: 200))
        #expect(summary.since == Date(timeIntervalSince1970: 100))
        #expect(fixture.reopen().summary.since == Date(timeIntervalSince1970: 100))
        summary.use(
            .api(.anthropic, "claude-sonnet-5-6", address: settings.cleanup.address(for: .anthropic)),
            now: Date(timeIntervalSince1970: 300))
        #expect(summary.since == Date(timeIntervalSince1970: 300))
    }
}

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
}
