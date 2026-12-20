import Foundation
import Synchronization
import Testing

@testable import MorseChatGPT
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

/// What a copy writes to a saved account besides a renewal.
enum ChatGPTWrite: Sendable, CaseIterable { case signOut, limit, signInAgain }

/// Two Morse copies on one Mac, such as a local build and the beta, share one Keychain record.
@Suite struct ChatGPTRenewalTests {
    private let folder = TestFolder()

    @Test("A second copy waits while the first renews, and gives up as unreachable after its patience")
    func lock() async throws {
        let id = UUID()
        let events = Mutex<[String]>([])
        let (released, release) = AsyncStream<Void>.makeStream()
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

    @Test("Another process (renew: false) never waits on the lock another copy holds: it answers at once")
    func noWaitWithoutRenewal() async throws {
        let keys = ProviderTestKeys()
        let fixture = try ChatGPTFixture()
        let signIn = ChatGPTAccounts(keys: keys, http: ProviderTestHTTP { try fixture.respond($0, lifetime: 1) })
        let profile = try await signIn.complete(fixture.attempt, callback: fixture.callback, returning: nil)
        let held = Mutex(false)
        let (released, release) = AsyncStream<Void>.makeStream()
        let holder = Task {
            try await ChatGPTRenewalLock(folder: folder.url).around(profile.id) {
                held.withLock { $0 = true }
                for await _ in released { break }
            }
        }
        // timing-ok: polls until the other copy holds the lock.
        while !held.withLock({ $0 }) { try await Task.sleep(for: .milliseconds(10)) }
        let tool = ChatGPTAccounts(
            keys: keys, http: ProviderTestHTTP { try fixture.respond($0) },
            renewal: ChatGPTRenewalLock(folder: folder.url))
        // The token is about to expire: a renewing caller would wait for the lock; this one is
        // told to ask in the app instead, before reaching it.
        await #expect(throws: ChatGPTError.renewInApp) { _ = try await tool.accessToken(for: profile.id, renew: false) }
        await #expect(throws: ChatGPTError.renewInApp) {
            _ = try await tool.withAccess(to: profile.id, renew: false) { $0 }
        }
        #expect(held.withLock { $0 })
        release.yield()
        release.finish()
        try await holder.value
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

    @Test(
        "A copy from before the lock renewed first: Morse uses its tokens and never signs out",
        arguments: [3600.0, 30.0])
    func olderCopy(theirLifetime: TimeInterval) async throws {
        let keys = ProviderTestKeys()
        let fixture = try ChatGPTFixture()
        let signIn = ChatGPTAccounts(keys: keys, http: ProviderTestHTTP { try fixture.respond($0, lifetime: 1) })
        let profile = try await signIn.complete(fixture.attempt, callback: fixture.callback, returning: nil)
        let account = "chatgpt.\(profile.id.uuidString)"
        let http = ProviderTestHTTP { request in
            guard renewal(request) == "renew" else { return try fixture.respond(request) }
            // The other copy saves its renewal, then OpenAI refuses the token it used up.
            let text = try #require(keys.key(for: account))
            var saved = try #require(try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
            var tokens = try #require(saved["tokens"] as? [String: Any])
            tokens["access"] = "theirs"
            tokens["refresh"] = "rotated"
            tokens["expires"] = Date.now.addingTimeInterval(theirLifetime).timeIntervalSinceReferenceDate
            saved["tokens"] = tokens
            try keys.setKey(
                String(decoding: try JSONSerialization.data(withJSONObject: saved), as: UTF8.self), for: account)
            return (400, #"{"error":{"code":"refresh_token_reused"}}"#)
        }
        let accounts = ChatGPTAccounts(keys: keys, http: http, renewal: ChatGPTRenewalLock(folder: folder.url))
        if theirLifetime > 60 {
            #expect(try await accounts.accessToken(for: profile.id) == "theirs")
        } else {
            // Theirs is about to expire: this attempt fails, and the next renews with their token.
            await #expect(throws: ChatGPTError.unavailable) { try await accounts.accessToken(for: profile.id) }
        }
        #expect(ChatGPTAccounts.savedProfile(profile.id, keys: keys)?.status == .ready)
    }

    @Test("The app's Keychain renews under the shared lock. Test credentials don't touch it.")
    func wiring() {
        let http = ProviderTestHTTP { _ in throw URLError(.badURL) }
        let app = ChatGPTAccounts(keys: Keychain(service: "morse-tests-\(UUID())"), http: http)
        #expect(app.renewal?.folder == ChatGPTRenewalLock.standard.folder)
        #expect(ChatGPTAccounts(keys: ProviderTestKeys(), http: http).renewal == nil)
    }

    @Test(
        "Signing out, a usage limit and signing in again wait while another copy renews",
        arguments: ChatGPTWrite.allCases)
    func writesWait(_ write: ChatGPTWrite) async throws {
        let keys = ProviderTestKeys()
        let fixture = try ChatGPTFixture()
        let signIn = ChatGPTAccounts(keys: keys, http: ProviderTestHTTP { try fixture.respond($0) })
        let profile = try await signIn.complete(fixture.attempt, callback: fixture.callback, returning: nil)
        let returning = try ChatGPTFixture(returning: true)
        let http = ProviderTestHTTP { request in
            switch request.url?.path {
            case "/.well-known/openid-configuration":
                return (
                    200,
                    #"{"issuer":"https://auth.openai.com","revocation_endpoint":"https://auth.openai.com/api/accounts/oauth/revoke"}"#
                )
            case "/api/accounts/oauth/revoke": return (200, "")
            default: return try returning.respond(request)
            }
        }
        let accounts = ChatGPTAccounts(keys: keys, http: http, renewal: ChatGPTRenewalLock(folder: folder.url))
        let account = "chatgpt.\(profile.id.uuidString)"
        let before = keys.key(for: account)
        let held = Mutex(false)
        let (released, release) = AsyncStream<Void>.makeStream()
        let other = Task {
            try await ChatGPTRenewalLock(folder: folder.url).around(profile.id) {
                held.withLock { $0 = true }
                for await _ in released { break }
            }
        }
        // timing-ok: polls until the other copy holds the lock.
        while !held.withLock({ $0 }) { try await Task.sleep(for: .milliseconds(10)) }
        let writing = Task {
            switch write {
            case .signOut: _ = try await accounts.signOut(profile.id)
            case .limit:
                await #expect(throws: ChatGPTError.usageLimit) {
                    try await accounts.withAccess(to: profile.id) { _ -> Void in throw ChatGPTError.usageLimit }
                }
            case .signInAgain:
                _ = try await accounts.complete(returning.attempt, callback: returning.callback, returning: profile.id)
            }
        }
        // timing-ok: an absence check; the write must wait for the other copy.
        try await Task.sleep(for: .milliseconds(200))
        #expect(keys.key(for: account) == before)
        release.yield()
        release.finish()
        try await other.value
        try await writing.value
        let status = ChatGPTAccounts.savedProfile(profile.id, keys: keys)?.status
        switch write {
        case .signOut: #expect(status == .signedOut)
        case .limit: #expect(status == .limited)
        case .signInAgain: #expect(status == .ready && keys.key(for: account) != before)
        }
    }
}
