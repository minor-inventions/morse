import Foundation
import Synchronization
import Testing

@testable import MorseChatGPT
@testable import MorseDictation
@testable import MorseModels

@Suite @MainActor struct PlanCleanupTests {
    @Test("Cleanup uses the chosen ChatGPT plan, only this transcript, and no assistant thread or API key")
    func standalone() async throws {
        let store = ProviderFixture()
        let fixture = try ChatGPTFixture()
        let calls = Mutex(0)
        let http = ProviderTestHTTP { request in
            if request.url?.host == "auth.openai.com" { return try fixture.respond(request) }
            calls.withLock { $0 += 1 }
            #expect(request.url?.absoluteString == "https://api.openai.com/v1/responses")
            #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer access")
            let data = try #require(request.httpBody)
            let body = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
            #expect(Set(body.keys) == ["model", "instructions", "input", "stream", "store"])
            #expect(body["model"] as? String == "quick")
            #expect(body["instructions"] as? String == CleanupPrompt.system)
            #expect(body["store"] as? Bool == false && body["stream"] as? Bool == true)
            let input = try #require(body["input"] as? [[String: String]])
            #expect(input == [["role": "user", "content": "<transcript>um move it</transcript>"]])
            return (
                200,
                """
                data: {"type":"response.output_text.delta","delta":"Move "}
                data: {"type":"response.output_text.delta","delta":"it."}
                data: {"type":"response.completed"}
                """
            )
        }
        let settings = store.reopen(http: http)
        try settings.saveKey("paid-key", for: .api(.openAI))
        let accounts = settings.assistant.providers.chatGPT
        let account = try await accounts.complete(fixture.attempt, callback: fixture.callback, returning: nil)
        let plan = ProviderConnection.chatGPT(account.id)
        try await settings.load(plan) { [.init(id: "quick", name: "Quick")] }
        #expect(!settings.selectPlanCleanup(account.id, model: "other"))
        #expect(settings.cleanup.forDictation == nil)
        #expect(settings.selectPlanCleanup(account.id, model: "quick"))
        #expect(settings.usedFor(plan.item) == ["Cleanup"])
        #expect(settings.usedFor(.api(.openAI)).isEmpty)
        let reopened = store.reopen(http: http)
        #expect(reopened.assistant.selection == nil)
        let engine = try #require(reopened.cleanup.forDictation)
        #expect(!engine.allowsBackup)
        #expect(try await engine.clean("um move it") == "Move it.")
        #expect(calls.withLock { $0 } == 1)
    }

    @Test("Empty and interrupted replies cannot erase a dictation. A plan limit pauses requests without using a key.")
    func failures() async throws {
        let store = ProviderFixture()
        let fixture = try ChatGPTFixture()
        let calls = Mutex(0)
        let settings = store.reopen(
            http: ProviderTestHTTP { request in
                if request.url?.host == "auth.openai.com" { return try fixture.respond(request) }
                #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer access")
                switch calls.withLock({
                    $0 += 1; return $0
                }) {
                case 1: return (200, #"data: {"type":"response.completed"}"#)
                case 2: return (200, #"data: {"type":"response.output_text.delta","delta":"Partial"}"#)
                default: return (429, #"{"error":{"code":"subscription_sharing_usage_limit_exceeded"}}"#)
                }
            })
        try settings.saveKey("unused-key", for: .api(.openAI))
        let profile = try await fixture.select(in: settings)
        try #require(settings.selectPlanCleanup(profile.id, model: "active"))
        let engine = try #require(settings.cleanup.forDictation)
        for failure in [CleanupError.unusable, .unusable, .planLimit, .planLimit] {
            await #expect(throws: failure) { try await engine.clean("test") }
        }
        #expect(settings.profile(.chatGPT(profile.id))?.status == .limited)
        // OpenAI's usage-limit wording, with the ChatGPT name kept in a compact message.
        let guidance = "Review your plan or this app’s limit in ChatGPT settings"
        for message in [
            CleanupError.planLimit.message(provider: "ChatGPT"), ChatGPTError.usageLimit.localizedDescription,
        ] {
            #expect(message.contains("ChatGPT usage limit reached. " + guidance))
        }
        #expect(calls.withLock { $0 } == 3)
        #expect(settings.hasKey(.api(.openAI)))
    }

    @Test("A failed model check keeps the plan choice. Confirmed removal and sign-out stop cleanup.")
    func unavailable() async throws {
        let store = ProviderFixture()
        let fixture = try ChatGPTFixture()
        let settings = store.reopen(
            http: ProviderTestHTTP { request in
                if request.url?.path.hasSuffix("/revoke") == true { return (200, "{}") }
                return try fixture.respond(request)
            })
        let profile = try await fixture.select(in: settings)
        let source = ProviderConnection.chatGPT(profile.id)
        try #require(settings.selectPlanCleanup(profile.id, model: "active"))
        do {
            try await settings.load(source) { throw AssistantError.offline }
            Issue.record("The offline check succeeded")
        } catch AssistantError.offline {}
        #expect(settings.cleanup.model == "active")
        try await settings.load(source) { [.init(id: "new", name: "New")] }
        #expect(settings.cleanup.model.isEmpty)
        let unavailable = try #require(settings.cleanup.forDictation)
        await #expect(throws: CleanupError.noModel) { try await unavailable.clean("test") }
        try #require(settings.selectPlanCleanup(profile.id, model: "new"))
        _ = try await settings.assistant.providers.chatGPT.signOut(profile.id)
        #expect(settings.cleanup.forDictation == nil)
        #expect(store.reopen().cleanup.forDictation == nil)
    }

    @Test(
        "A cancelled take stops waiting for renewal. Changing consent during renewal withholds the text.",
        arguments: [true, false])
    func renewal(cancel: Bool) async throws {
        let store = ProviderFixture()
        let http = try PausedRenewal()
        let settings = store.reopen(http: http)
        let profile = try await http.fixture.select(in: settings)
        try #require(settings.selectPlanCleanup(profile.id, model: "active"))
        let cleanup = settings.cleanup.makeCleanup(allowed: { settings.cleanup.enabled })
        let task = Task { try await cleanup.clean("synthetic") }
        let watchdog = Task {
            // timing-ok: only rescues a stuck renewal. The test waits for events on both paths.
            try await Task.sleep(for: .seconds(60))
            Issue.record("A cancelled cleanup waited for a shared credential renewal")
            http.started.continuation.finish()
            http.resume.continuation.finish()
        }
        defer { watchdog.cancel(); http.resume.continuation.finish() }
        for await _ in http.started.stream { break }
        if cancel {
            task.cancel()
        } else {
            settings.cleanup.enabled = false
            http.resume.continuation.finish()
        }
        await #expect(throws: CancellationError.self) { try await task.value }
        http.resume.continuation.finish()
        let accounts = settings.assistant.providers.chatGPT
        #expect(try await accounts.accessToken(for: profile.id) == "renewed")
        #expect(http.sent.withLock { $0 } == 0)
    }
}

private final class PausedRenewal: HTTP {
    let fixture: ChatGPTFixture
    let started = AsyncStream<Void>.makeStream()
    let resume = AsyncStream<Void>.makeStream()
    let sent = Mutex(0)

    init() throws { fixture = try ChatGPTFixture() }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let url = try #require(request.url)
        let result: (Int, String)
        if url.host == "api.openai.com" {
            sent.withLock { $0 += 1 }
            throw URLError(.unsupportedURL)
        } else if let data = request.httpBody,
            String(decoding: data, as: UTF8.self).contains("grant_type=refresh_token")
        {
            started.continuation.yield()
            for await _ in resume.stream {}
            result = (
                200, #"{"access_token":"renewed","refresh_token":"next","token_type":"Bearer","expires_in":3600}"#
            )
        } else {
            result = try fixture.respond(request, lifetime: 10)
        }
        return (
            Data(result.1.utf8), HTTPURLResponse(url: url, statusCode: result.0, httpVersion: nil, headerFields: nil)!
        )
    }
}
