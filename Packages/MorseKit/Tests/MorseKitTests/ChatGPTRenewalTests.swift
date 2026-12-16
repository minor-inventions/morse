import Foundation
import Synchronization
import Testing

@testable import MorseModels

/// A provider that can take its time, like a real token endpoint.
private struct SlowHTTP: HTTP {
    let respond: @Sendable (URLRequest) async throws -> (Int, String)

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (status, text) = try await respond(request)
        return (
            Data(text.utf8),
            HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        )
    }
}

private func renewal(_ request: URLRequest) -> String? {
    let body = String(decoding: request.httpBody ?? Data(), as: UTF8.self)
    guard body.contains("grant_type=refresh_token") else { return nil }
    return body.contains("refresh_token=renew") ? "renew" : "other"
}

/// Two Morse copies on one Mac, such as a local build and the beta, share one Keychain record.
@Suite struct ChatGPTRenewalTests {
    private let folder = TestFolder()

    @Test("A second copy waits while the first renews, and gives up as unreachable after its patience")
    func lock() async throws {
        let id = UUID()
        let events = Mutex<[String]>([])
        let (release, released) = AsyncStream<Void>.makeStream()
        let lock = ChatGPTRenewalLock(folder: folder.url)
        let first = Task {
            try await lock.around(id) {
                events.withLock { $0.append("first") }
                for await _ in released { break }
                events.withLock { $0.append("first done") }
            }
        }
        // timing-ok: polls until the first copy holds the lock.
        while events.withLock({ $0.isEmpty }) { try await Task.sleep(for: .milliseconds(10)) }
        await #expect(throws: ChatGPTError.unavailable) {
            try await ChatGPTRenewalLock(folder: folder.url).around(id, patience: .milliseconds(200)) {
                Issue.record("Renewed beside another copy")
            }
        }
        let second = Task {
            try await ChatGPTRenewalLock(folder: folder.url).around(id) { events.withLock { $0.append("second") } }
        }
        // timing-ok: an absence check; the second copy must still be waiting.
        try await Task.sleep(for: .milliseconds(200))
        #expect(events.withLock { $0 } == ["first"])
        release.yield()
        release.finish()
        try await first.value
        try await second.value
        #expect(events.withLock { $0 } == ["first", "first done", "second"])
    }

    @Test("Two copies that both see an expired token renew it once, and both stay signed in")
    func together() async throws {
        let keys = ProviderTestKeys()
        let fixture = try ChatGPTFixture()
        let signIn = ChatGPTAccounts(keys: keys, http: ProviderTestHTTP { try fixture.respond($0, lifetime: 1) })
        let profile = try await signIn.complete(fixture.attempt, callback: fixture.callback, returning: nil)
        let renewals = Mutex(0)
        let http = SlowHTTP { request in
            switch renewal(request) {
            case "renew":
                guard
                    renewals.withLock({
                        $0 += 1; return $0
                    }) == 1
                else {
                    return (400, #"{"error":{"code":"refresh_token_reused"}}"#)
                }
                // timing-ok: pacing only. A copy that arrives later finds the new token and sends nothing.
                try await Task.sleep(for: .milliseconds(300))
                return (
                    200, #"{"access_token":"next","refresh_token":"rotated","token_type":"Bearer","expires_in":3600}"#
                )
            case nil: return try fixture.respond(request)
            default:
                Issue.record("Renewed the rotated token again")
                return (400, #"{"error":{"code":"refresh_token_reused"}}"#)
            }
        }
        let local = ChatGPTAccounts(keys: keys, http: http, renewal: ChatGPTRenewalLock(folder: folder.url))
        let beta = ChatGPTAccounts(keys: keys, http: http, renewal: ChatGPTRenewalLock(folder: folder.url))
        async let fromLocal = local.accessToken(for: profile.id)
        async let fromBeta = beta.accessToken(for: profile.id)
        let tokens = try await [fromLocal, fromBeta]
        #expect(tokens == ["next", "next"])
        #expect(renewals.withLock { $0 } == 1)
        #expect(ChatGPTAccounts.savedProfile(profile.id, keys: keys)?.status == .ready)
    }

    @Test("A copy from before the lock renewed first: Morse uses its tokens instead of signing out")
    func olderCopy() async throws {
        let keys = ProviderTestKeys()
        let fixture = try ChatGPTFixture()
        let signIn = ChatGPTAccounts(keys: keys, http: ProviderTestHTTP { try fixture.respond($0, lifetime: 1) })
        let profile = try await signIn.complete(fixture.attempt, callback: fixture.callback, returning: nil)
        let account = "chatgpt.\(profile.id.uuidString)"
        let http = ProviderTestHTTP { request in
            guard renewal(request) == "renew" else { return try fixture.respond(request) }
            // The other copy saves its renewal, then OpenAI refuses the token it used up.
            var saved = try #require(
                try JSONSerialization.jsonObject(with: Data(try #require(keys.key(for: account)).utf8))
                    as? [String: Any])
            var tokens = try #require(saved["tokens"] as? [String: Any])
            tokens["access"] = "theirs"
            tokens["refresh"] = "rotated"
            tokens["expires"] = Date.now.addingTimeInterval(3600).timeIntervalSinceReferenceDate
            saved["tokens"] = tokens
            try keys.setKey(
                String(decoding: try JSONSerialization.data(withJSONObject: saved), as: UTF8.self), for: account)
            return (400, #"{"error":{"code":"refresh_token_reused"}}"#)
        }
        let accounts = ChatGPTAccounts(keys: keys, http: http, renewal: ChatGPTRenewalLock(folder: folder.url))
        #expect(try await accounts.accessToken(for: profile.id) == "theirs")
        #expect(ChatGPTAccounts.savedProfile(profile.id, keys: keys)?.status == .ready)
    }

    @Test("The app's Keychain renews under the shared lock. Test credentials don't touch it.")
    func wiring() {
        let http = ProviderTestHTTP { _ in throw URLError(.badURL) }
        let app = ChatGPTAccounts(keys: Keychain(service: "morse-tests-\(UUID())"), http: http)
        #expect(app.renewal?.folder == ChatGPTRenewalLock.standard.folder)
        #expect(ChatGPTAccounts(keys: ProviderTestKeys(), http: http).renewal == nil)
    }

    @Test("Signed out in another copy during renewal: Morse stays signed out and revokes the new token")
    func signedOutElsewhere() async throws {
        let keys = ProviderTestKeys()
        let fixture = try ChatGPTFixture()
        let signIn = ChatGPTAccounts(keys: keys, http: ProviderTestHTTP { try fixture.respond($0, lifetime: 1) })
        let profile = try await signIn.complete(fixture.attempt, callback: fixture.callback, returning: nil)
        let account = "chatgpt.\(profile.id.uuidString)"
        let revoked = Mutex<[String]>([])
        let http = ProviderTestHTTP { request in
            let body = String(decoding: request.httpBody ?? Data(), as: UTF8.self)
            switch request.url?.path {
            case "/.well-known/openid-configuration":
                return (
                    200,
                    #"{"issuer":"https://auth.openai.com","revocation_endpoint":"https://auth.openai.com/api/accounts/oauth/revoke"}"#
                )
            case "/api/accounts/oauth/revoke":
                revoked.withLock { $0.append(body) }
                return (200, "")
            default:
                guard renewal(request) == "renew" else { return try fixture.respond(request) }
                // The other copy signs out while this renewal is in flight.
                var saved = try #require(
                    try JSONSerialization.jsonObject(with: Data(try #require(keys.key(for: account)).utf8))
                        as? [String: Any])
                saved["tokens"] = nil
                try keys.setKey(
                    String(decoding: try JSONSerialization.data(withJSONObject: saved), as: UTF8.self), for: account)
                return (
                    200, #"{"access_token":"next","refresh_token":"rotated","token_type":"Bearer","expires_in":3600}"#
                )
            }
        }
        let accounts = ChatGPTAccounts(keys: keys, http: http, renewal: ChatGPTRenewalLock(folder: folder.url))
        await #expect(throws: ChatGPTError.signIn) { try await accounts.accessToken(for: profile.id) }
        #expect(ChatGPTAccounts.savedProfile(profile.id, keys: keys)?.status == .signedOut)
        #expect(revoked.withLock { $0 }.map { $0.contains("token=rotated") } == [true])
    }
}
