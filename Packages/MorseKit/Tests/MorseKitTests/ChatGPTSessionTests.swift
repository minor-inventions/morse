import Foundation
import Synchronization
import Testing

@testable import MorseModels

struct ChatGPTFixture: Sendable {
    let attempt: ChatGPTAuthorization
    let callback: URL
    let identity: TestOpenAIIdentity

    init(client: String = "issued", subject: String = "person", returning: Bool = false) throws {
        let redirect = URL(string: "http://127.0.0.1:51113/auth/callback")!
        let flow = ChatGPTAuthorization(hostID: UUID(), redirect: redirect, clientID: returning ? client : nil)
        attempt = flow
        identity = try TestOpenAIIdentity(nonce: flow.nonce, client: client, subject: subject)
        let state = URLComponents(url: flow.url, resolvingAgainstBaseURL: false)?.queryItems?.first {
            $0.name == "state"
        }
        callback = redirect.appending(queryItems: [
            try #require(state), .init(name: "client_id", value: client), .init(name: "code", value: "a+b&=c"),
        ])
    }

    @MainActor func select(in settings: ProviderSettings) async throws -> ChatGPTAccount {
        let profile = try await settings.assistant.providers.chatGPT.complete(
            attempt, callback: callback, returning: nil)
        let choice = ModelSelection(connection: .chatGPT(profile.id), modelID: "active")
        try await settings.load(choice.connection) { [.init(id: choice.modelID, name: "Active")] }
        try #require(settings.select(choice))
        return profile
    }

    func respond(_ request: URLRequest, scope: String = "chatgpt.tokens.use.direct", lifetime: Int = 3600) throws
        -> (Int, String)
    {
        switch request.url?.absoluteString {
        case "https://auth.openai.com/.well-known/jwks.json": return (200, identity.jwks)
        case "https://auth.openai.com/api/accounts/oauth/token":
            let body = String(decoding: try #require(request.httpBody), as: UTF8.self)
            #expect(body.contains("code=a%2Bb%26%3Dc"))
            #expect(!body.contains("client_secret"))
            #expect(body.contains("resource=https%3A%2F%2Fapi.openai.com%2Fv1"))
            #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/x-www-form-urlencoded")
            return (
                200,
                """
                {"id_token":"\(identity.token)","access_token":"access","refresh_token":"renew","token_type":"Bearer",
                "scope":"openid \(scope)","expires_in":\(lifetime)}
                """
            )
        default: throw URLError(.badURL)
        }
    }
}

@Suite struct ChatGPTSessionTests {
    @Test("Only a validated account with plan access can be used, including after a restart")
    func signIn() async throws {
        let fixture = try ChatGPTFixture()
        let keys = ProviderTestKeys()
        let noPlan = ChatGPTAccounts(keys: keys, http: ProviderTestHTTP { try fixture.respond($0, scope: "email") })
        let disabled = try await noPlan.complete(fixture.attempt, callback: fixture.callback, returning: nil)
        #expect(disabled.status == .needsPermission)
        await #expect(throws: ChatGPTError.permission) { try await noPlan.accessToken(for: disabled.id) }
        let accounts = ChatGPTAccounts(keys: keys, http: ProviderTestHTTP { try fixture.respond($0) })
        #expect(ChatGPTAccounts.savedProfile(disabled.id, keys: keys) == disabled)
        let profile = try await accounts.complete(fixture.attempt, callback: fixture.callback, returning: disabled.id)
        #expect(profile.id == disabled.id && profile.status == .ready)
        #expect(profile.label.contains("person@example.com"))
        let restored = ChatGPTAccounts(
            keys: keys, http: ProviderTestHTTP { _ in throw URLError(.notConnectedToInternet) })
        #expect(try await restored.accessToken(for: profile.id) == "access")
        await #expect(throws: ChatGPTError.signIn) { try await restored.accessToken(for: UUID()) }
    }
}

extension ChatGPTSessionTests {
    @Test("Reauthorization rejects a different identity even with the same email and issued client")
    func wrongIdentity() async throws {
        let keys = ProviderTestKeys()
        let original = try ChatGPTFixture()
        let accounts = ChatGPTAccounts(keys: keys, http: ProviderTestHTTP { try original.respond($0) })
        let saved = try await accounts.complete(original.attempt, callback: original.callback, returning: nil)
        let other = try ChatGPTFixture(subject: "another-person", returning: true)
        let returning = ChatGPTAccounts(keys: keys, http: ProviderTestHTTP { try other.respond($0, scope: "email") })
        await #expect(throws: ChatGPTError.invalidIdentity) {
            try await returning.complete(other.attempt, callback: other.callback, returning: saved.id)
        }
        #expect(ChatGPTAccounts.savedProfile(saved.id, keys: keys) == saved)
        #expect(try await returning.accessToken(for: saved.id) == "access")
    }

    @MainActor
    @Test("Only a terminal renewal failure disables the active assistant, including after a restart")
    func revokedAccount() async throws {
        guard AssistantSettings.Cloud.available.contains(.chatGPT) else { return }
        let test = ProviderFixture()
        let fixture = try ChatGPTFixture()
        let temporary = Mutex(true)
        let http = ProviderTestHTTP { request in
            if String(decoding: request.httpBody ?? Data(), as: UTF8.self).contains("grant_type=refresh_token") {
                if temporary.withLock({ $0 }) { return (503, #"{"detail":"later"}"#) }
                return (400, #"{"error":{"code":"refresh_token_reused","param":null}}"#)
            }
            return try fixture.respond(request, lifetime: 1)
        }
        let providers = test.reopen(http: http)
        let settings = providers.assistant
        settings.brain = .cloud
        try providers.saveKey("paid-key", for: .api(.openAI))
        let profile = try await fixture.select(in: providers)
        let connection = try #require(settings.connection)
        var changed = false
        settings.onSelectionChange = { changed = $0 }
        await #expect(throws: ChatGPTError.unavailable) { try await settings.providers.models(for: connection) }
        #expect(settings.isOn && !changed)
        temporary.withLock { $0 = false }
        await #expect(throws: ChatGPTError.signIn) { try await settings.providers.models(for: connection) }
        #expect(changed && !settings.isOn && settings.selection == nil)
        #expect(settings.chatGPTID == nil)
        #expect(settings.accountIssue == .signIn)
        let restored = test.reopen().assistant
        #expect(!restored.isOn && restored.chatGPTIDs == [profile.id])
        #expect(ChatGPTAccounts.savedProfile(profile.id, keys: test.keys)?.status == .signedOut)
        #expect(throws: AssistantError.self) { try restored.makeAssistant() }
        settings.cloud = .openAI
        #expect(settings.accountIssue == nil)
    }

    @Test("Parallel requests renew a rotating grant once and sign-out revokes its replacement")
    func refreshAndSignOut() async throws {
        let fixture = try ChatGPTFixture()
        let keys = ProviderTestKeys()
        let refreshes = Mutex(0)
        let http = ProviderTestHTTP { request in
            let body = String(decoding: request.httpBody ?? Data(), as: UTF8.self)
            if body.contains("grant_type=refresh_token") {
                #expect(body.contains("client_id=issued") && body.contains("refresh_token=renew"))
                #expect(!body.contains("scope"))
                refreshes.withLock { $0 += 1 }
                return (
                    200, #"{"access_token":"next","refresh_token":"rotated","token_type":"Bearer","expires_in":3600}"#
                )
            }
            if request.url?.path == "/.well-known/openid-configuration" {
                return (
                    200,
                    #"{"issuer":"https://auth.openai.com","revocation_endpoint":"https://auth.openai.com/api/accounts/oauth/revoke"}"#
                )
            }
            if request.url?.path == "/api/accounts/oauth/revoke" {
                #expect(body.contains("token=rotated"))
                #expect(body.contains("token_type_hint=refresh_token") && body.contains("client_id=issued"))
                return (200, "")
            }
            return try fixture.respond(request, lifetime: 1)
        }
        let accounts = ChatGPTAccounts(keys: keys, http: http)
        let profile = try await accounts.complete(fixture.attempt, callback: fixture.callback, returning: nil)
        async let first = accounts.accessToken(for: profile.id)
        async let second = accounts.accessToken(for: profile.id)
        let renewed = try await [first, second]
        #expect(renewed == ["next", "next"])
        #expect(refreshes.withLock { $0 } == 1)
        let restarted = ChatGPTAccounts(keys: keys, http: http)
        #expect(try await restarted.accessToken(for: profile.id) == "next")
        #expect(try await restarted.signOut(profile.id))
        await #expect(throws: ChatGPTError.signIn) { try await restarted.accessToken(for: profile.id) }
        let registration = try #require(ChatGPTAccounts.savedProfile(profile.id, keys: keys))
        #expect(registration.label == profile.label && registration.status == .signedOut)
    }
}

extension ChatGPTSessionTests {
    @Test("Only granted scopes authorize plan use, and a renewal must replace the spent refresh token")
    func explicitGrant() async throws {
        let missing = ChatGPTOAuth(
            http: ProviderTestHTTP { _ in
                (200, #"{"access_token":"access","id_token":"id","token_type":"Bearer","expires_in":3600}"#)
            })
        let identityOnly = try await missing.exchange(["scope": ChatGPTAuthorization.permission])
        #expect(!identityOnly.allowsPlan)
        let prior = ChatGPTOAuth.Tokens(
            access: "old", refresh: "spent", identity: "id", scopes: [ChatGPTAuthorization.permission],
            expires: .distantPast, earliestRefresh: nil)
        await #expect(throws: ChatGPTError.invalidIdentity) {
            try await missing.exchange(["grant_type": "refresh_token"], replacing: prior)
        }
    }
}
