import Foundation
import MorseContext
import MorseCore
import Synchronization
import Testing

@testable import MorseChatGPT
@testable import MorseModels

/// A ChatGPT plan behind Do it's planner: its models, its stream, and what its failures do to the account.
@Suite struct ChatGPTPlanTests {
    @Test("A plan lists only visible models in account order and streams the selected one without API billing")
    func answers() async throws {
        let fixture = try ChatGPTFixture()
        let keys = ProviderTestKeys()
        try keys.setKey("paid-key", for: "openai-compatible:api.openai.com")
        let http = ProviderTestHTTP { request in
            if request.url?.host == "auth.openai.com" { return try fixture.respond(request) }
            #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer access")
            switch request.url?.absoluteString {
            case "https://api.openai.com/v1/models":
                #expect(request.httpBody == nil)
                return (
                    200,
                    """
                    {"models":[{"slug":"z","display_name":"Zoom","visibility":"list"},
                    {"slug":"hidden","display_name":"Private","visibility":"hide"},
                    {"slug":"gpt-live-1.2","visibility":"list"},
                    {"slug":"a","display_name":"Apple","visibility":"list"}]}
                    """
                )
            case "https://api.openai.com/v1/responses":
                let data = try #require(request.httpBody)
                let body = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
                #expect(body["store"] as? Bool == false && body["stream"] as? Bool == true)
                #expect(body["model"] as? String == "z")
                #expect(body["tools"] == nil && body["previous_response_id"] == nil)
                #expect(body["instructions"] as? String == "Plan.")
                let input = try #require(body["input"] as? [[String: Any]])
                #expect(input.map { $0["role"] as? String } == ["user"])
                #expect(String(decoding: data, as: UTF8.self).contains("Where?"))
                let content = try #require(input.last?["content"] as? [[String: String]])
                #expect(content.last?["image_url"] == "data:image/jpeg;base64,AQID")
                return (
                    200,
                    """
                    data: {"type":"response.reasoning_text.delta","delta":"secret"}
                    data: {"type":"response.other.delta","delta":{"private":"ignored"}}
                    data: {"type":"response.output_text.delta","delta":"Top "}
                    data: {"type":"response.output_text.delta","delta":"right."}
                    data: {"type":"response.completed"}
                    """
                )
            default: throw URLError(.badURL)
            }
        }
        let providers = ModelProviders(keys: keys, http: http)
        let account = try await providers.chatGPT.complete(fixture.attempt, callback: fixture.callback, returning: nil)
        let connection = ProviderConnection.chatGPT(account.id)
        let models = try await providers.models(for: connection)
        #expect(models.map(\.id) == ["z", "a"])
        #expect(models.map(\.name) == ["Zoom", "Apple"])
        let planner = try providers.planner(for: ModelSelection(connection: connection, modelID: "z"))
        var pieces: [String] = []
        for try await piece in planner.plan(PlannerTurn(instructions: "Plan.", text: "Where?", frame: Data([1, 2, 3])))
        {
            pieces.append(piece)
        }
        #expect(pieces == ["Top ", "right."])
    }
}

extension ChatGPTPlanTests {
    @Test(
        "Signing out cancels requests before the headers arrive and between streamed lines", arguments: [true, false])
    func cancelOnSignOut(betweenLines: Bool) async throws {
        let keys = ProviderTestKeys()
        let fixture = try ChatGPTFixture()
        let auth = ChatGPTAccounts(keys: keys, http: ProviderTestHTTP { try fixture.respond($0) })
        let profile = try await auth.complete(fixture.attempt, callback: fixture.callback, returning: nil)
        let pending = PendingRequest(betweenLines: betweenLines)
        let providers = ModelProviders(keys: keys, http: pending)
        let selection = ModelSelection(connection: .chatGPT(profile.id), modelID: "draft")
        let planner = try providers.planner(for: selection)
        let job = Task {
            defer { pending.started.continuation.finish() }
            for try await _ in planner.plan(Self.turn) {
                pending.started.continuation.finish()
            }
        }
        for await _ in pending.started.stream {}
        // The discovery endpoint refuses revocation. Work must still stop locally.
        #expect(try await !providers.chatGPT.signOut(profile.id))
        pending.release.continuation.finish()
        pending.events.continuation.finish()
        await #expect(throws: CancellationError.self) { try await job.value }
    }

    private struct PendingRequest: HTTP {
        let betweenLines: Bool
        let started = AsyncStream<Void>.makeStream()
        let release = AsyncStream<Void>.makeStream()
        let events = AsyncThrowingStream<String, any Error>.makeStream()

        func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
            try await ProviderTestHTTP { _ in (403, "") }.send(request)
        }

        func lines(_ request: URLRequest) async throws -> (AsyncThrowingStream<String, any Error>, HTTPURLResponse) {
            if betweenLines {
                events.continuation.yield(#"data: {"type":"response.output_text.delta","delta":"Partial"}"#)
            } else {
                started.continuation.finish()
                for await _ in release.stream {}
                if Task.isCancelled { throw URLError(.cancelled) }
            }
            let (_, response) = try await ProviderTestHTTP { _ in (200, "") }.send(request)
            return (events.stream, response)
        }
    }

    static let turn = PlannerTurn(instructions: "Plan.", text: "Open Mail", frame: nil)

    @Test("Ordinary throttling, transient failures and incomplete replies leave the account usable")
    func interrupted() async throws {
        let fixture = try ChatGPTFixture()
        let keys = ProviderTestKeys()
        let auth = ChatGPTAccounts(keys: keys, http: ProviderTestHTTP { try fixture.respond($0) })
        let profile = try await auth.complete(fixture.attempt, callback: fixture.callback, returning: nil)
        let failures: [(Int, String, AssistantError)] = [
            (429, #"{"error":{"code":"rate_limit_exceeded"}}"#, .busy),
            (200, #"data: {"type":"response.incomplete"}"#, .cutOff),
            (200, #"data: {"type":"response.output_text.delta","delta":"Partial"}"#, .cutOff),
            (200, #"data: {"type":"response.output_text.delta","delta":{}}"#, .cutOff),
            (200, "data: [DONE]", .cutOff),
            (200, #"data: {"type":"response.refusal.delta","delta":"No."}"#, .refused),
            (
                200, #"data: {"type":"error","code":"subscription_sharing_usage_unavailable"}"#,
                .notSetUp(ChatGPTError.unavailable.localizedDescription)
            ),
        ]
        for (status, reply, expected) in failures {
            let providers = ModelProviders(keys: keys, http: ProviderTestHTTP { _ in (status, reply) })
            let selection = ModelSelection(connection: .chatGPT(profile.id), modelID: "writer")
            let planner = try providers.planner(for: selection)
            await #expect(throws: expected) {
                for try await _ in planner.plan(Self.turn) {}
            }
            #expect(try await providers.chatGPT.accessToken(for: profile.id) == "access")
        }
    }

    @Test("A confirmed plan limit pauses only this account until the user resumes", arguments: [true, false])
    func planLimit(midstream: Bool) async throws {
        let fixture = try ChatGPTFixture()
        let keys = ProviderTestKeys()
        let requests = Mutex(0)
        let http = ProviderTestHTTP { request in
            if request.url?.host == "auth.openai.com" { return try fixture.respond(request) }
            requests.withLock { $0 += 1 }
            let error = #"{"error":{"code":"subscription_sharing_usage_limit_exceeded","message":"private"}}"#
            if !midstream { return (429, error) }
            return (200, #"data: {"type":"response.failed","response":\#(error)}"#)
        }
        let providers = ModelProviders(keys: keys, http: http)
        let accounts = providers.chatGPT
        let profile = try await accounts.complete(fixture.attempt, callback: fixture.callback, returning: nil)
        let selection = ModelSelection(connection: .chatGPT(profile.id), modelID: "writer")
        let planner = try providers.planner(for: selection)
        for _ in 0..<2 {
            await #expect(throws: AssistantError.notSetUp(ChatGPTError.usageLimit.localizedDescription)) {
                for try await _ in planner.plan(Self.turn) {}
            }
        }
        #expect(requests.withLock { $0 } == 1)
        let restarted = ModelProviders(keys: keys, http: http)
        #expect(ChatGPTAccounts.savedProfile(profile.id, keys: keys)?.status == .limited)
        await #expect(throws: ChatGPTError.usageLimit) { try await restarted.models(for: selection.connection) }
        try await restarted.chatGPT.resume(profile.id)
        #expect(try await restarted.chatGPT.accessToken(for: profile.id) == "access")
    }
}
