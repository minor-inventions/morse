import Foundation
import Synchronization
import Testing

@testable import MorseModels

@Suite struct ChatGPTAccessTests {
    @Test("Token renewal honors fractional seconds in the earliest refresh time")
    func refreshTime() async throws {
        let http = ProviderTestHTTP { _ in
            (
                200,
                """
                {"access_token":"access","token_type":"Bearer","id_token":"test","expires_in":3600,
                "earliest_refresh_at":"2026-12-14T13:02:00.125Z"}
                """
            )
        }
        let tokens = try await ChatGPTOAuth(http: http).exchange([:])
        #expect(tokens.earliestRefresh?.timeIntervalSince1970 == 1_797_253_320.125)
    }

    @Test("A late limit belongs to the same session across renewal but never across sign-in", arguments: [true, false])
    func lateLimit(reauthorize: Bool) async throws {
        let fixture = try ChatGPTFixture()
        let http = ProviderTestHTTP { request in
            let body = String(decoding: request.httpBody ?? Data(), as: UTF8.self)
            if body.contains("grant_type=refresh_token") {
                if body.contains("refresh_token=renew") {
                    return (
                        200, #"{"access_token":"first","refresh_token":"next","token_type":"Bearer","expires_in":1}"#
                    )
                }
                return (
                    200, #"{"access_token":"second","refresh_token":"last","token_type":"Bearer","expires_in":3600}"#
                )
            }
            return try fixture.respond(request, lifetime: 1)
        }
        let accounts = ChatGPTAccounts(keys: ProviderTestKeys(), http: http)
        let profile = try await accounts.complete(fixture.attempt, callback: fixture.callback, returning: nil)
        await #expect(throws: ChatGPTError.usageLimit) {
            try await accounts.withAccess(to: profile.id) { token -> Void in
                #expect(token == "first")
                if reauthorize {
                    _ = try await accounts.complete(fixture.attempt, callback: fixture.callback, returning: profile.id)
                } else {
                    #expect(try await accounts.accessToken(for: profile.id) == "second")
                }
                throw ChatGPTError.usageLimit
            }
        }
        #expect(await accounts.profiles([profile.id]).first?.status == (reauthorize ? .ready : .limited))
    }

    @MainActor
    @Test("Switching to a ChatGPT plan never activates API billing in an older installed build")
    func downgrade() throws {
        let defaults = UserDefaults(suiteName: "plan-settings-\(UUID())")!
        let keys = ProviderTestKeys()
        let settings = AssistantSettings(defaults: defaults, keys: keys)
        settings.brain = .cloud
        try settings.setKey("paid", for: .openAI)
        settings.cloud = .chatGPT
        // Previous builds treat an unknown cloud provider as OpenAI but an unknown brain as off.
        func legacyBrain() -> AssistantSettings.Brain {
            defaults.string(forKey: "assistantBrain").flatMap(AssistantSettings.Brain.init(rawValue:))
                ?? .off
        }
        #expect(legacyBrain() == .off)
        settings.brain = .local
        #expect(legacyBrain() == .local)
        settings.brain = .cloud
        #expect(legacyBrain() == .off)
        let restored = AssistantSettings(defaults: defaults, keys: keys)
        #expect(!restored.isOn && restored.selection == nil)
        settings.cloud = .openAI
        #expect(legacyBrain() == .cloud)
        #expect(
            try AssistantSettings(defaults: defaults, keys: keys).makeAssistant()
                is OpenAICompatibleAssistant)
    }

    @Test("A confirmed denial stops plan requests even after restart", arguments: [true, false])
    @MainActor func denied(catalog: Bool) async throws {
        guard AssistantSettings.Cloud.available.contains(.chatGPT) else { return }
        let defaults = UserDefaults(suiteName: "plan-settings-\(UUID())")!
        let keys = ProviderTestKeys()
        let fixture = try ChatGPTFixture()
        let requests = Mutex(0)
        let http = ProviderTestHTTP { request in
            if request.url?.host == "auth.openai.com" { return try fixture.respond(request) }
            requests.withLock { $0 += 1 }
            if catalog { return (403, #"{"error":{"code":"subscription_sharing_user_not_eligible"}}"#) }
            return (
                200,
                #"data: {"type":"response.failed","response":{"error":{"code":"chatpass_v2_scope_not_authorized"}}}"#
            )
        }
        let settings = AssistantSettings(defaults: defaults, keys: keys, http: http)
        settings.brain = .cloud
        settings.cloud = .chatGPT
        let accounts = settings.providers.chatGPT
        let account = try await accounts.complete(
            fixture.attempt, callback: fixture.callback, returning: nil)
        settings.chooseChatGPT(account)
        settings.cloudModel = "choice"
        let connection = try #require(settings.connection)
        #expect(settings.isOn)
        if catalog {
            await #expect(throws: ChatGPTError.permission) {
                try await settings.providers.models(for: connection)
            }
        } else {
            let assistant = try settings.makeAssistant()
            await #expect(throws: AssistantError.notSetUp(ChatGPTError.permission.localizedDescription)) {
                for try await _ in assistant.answer(Question(text: "Ask")) {}
            }
        }
        #expect(!settings.isOn && settings.selection == nil)
        #expect(settings.accountIssue == .permission)
        let restored = AssistantSettings(defaults: defaults, keys: keys, http: http)
        #expect(!restored.isOn && restored.chatGPTID == account.id)
        await #expect(throws: ChatGPTError.permission) {
            try await restored.providers.models(for: connection)
        }
        #expect(requests.withLock { $0 } == 1)
    }

    @Test("Sign-out clears credentials on this Mac before waiting for the revocation service")
    func offlineSignOut() async throws {
        let fixture = try ChatGPTFixture()
        let keys = ProviderTestKeys()
        let signIn = ChatGPTAccounts(keys: keys, http: ProviderTestHTTP { try fixture.respond($0) })
        let account = try await signIn.complete(
            fixture.attempt, callback: fixture.callback, returning: nil)
        let slow = SlowRevocation()
        let accounts = ChatGPTAccounts(keys: keys, http: slow)
        let signOut = Task {
            defer { slow.started.continuation.finish() }
            return try await accounts.signOut(account.id)
        }
        for await _ in slow.started.stream {}
        let restored = ChatGPTAccounts(keys: keys, http: slow)
        #expect(await restored.profiles([account.id]).first?.status == .signedOut)
        slow.finish.continuation.finish()
        #expect(try await !signOut.value)
    }

    private struct SlowRevocation: HTTP {
        let started = AsyncStream<Void>.makeStream()
        let finish = AsyncStream<Void>.makeStream()

        func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
            started.continuation.finish()
            for await _ in finish.stream {}
            return try await ProviderTestHTTP { _ in (403, "") }.send(request)
        }
    }
}
