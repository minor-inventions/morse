import CryptoKit
import Foundation
import MorseModelCore
import Synchronization
import Testing

@testable import MorseChatGPT
@testable import MorseDictation
@testable import MorseModels

@Suite struct ChatGPTSignInTests {
    private let redirect = URL(string: "http://127.0.0.1:51113/auth/callback")!

    private func parameters(_ url: URL) -> [String: String] {
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        return Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value ?? "") })
    }

    @Test("New sign-ins name Morse and exchange the issued client with fresh state, nonce and PKCE")
    func registration() throws {
        let host = UUID()
        let first = ChatGPTAuthorization(hostID: host, redirect: redirect)
        let next = ChatGPTAuthorization(hostID: host, redirect: redirect)
        let fields = parameters(first.url)
        let other = parameters(next.url)
        #expect(first.url.host == "auth.openai.com")
        #expect(first.url.path == "/api/accounts/authorize")
        #expect(fields["agent_name_hint"] == "Morse")
        #expect(fields["client_id"] == "dynamic_agent_client")
        #expect(fields["ext_agent_host_id"] == other["ext_agent_host_id"])
        #expect(fields["scope"]?.contains("chatgpt.tokens.use.direct") == true)
        #expect(fields["redirect_uri"] == redirect.absoluteString)
        #expect(fields["state"] != other["state"])
        #expect(fields["nonce"] != other["nonce"])
        #expect(fields["code_challenge"] != other["code_challenge"])
        let callback = redirect.appending(queryItems: [
            .init(name: "state", value: fields["state"]), .init(name: "code", value: "x+y&="),
            .init(name: "client_id", value: "issued"),
        ])
        let grant = try first.grant(callback)
        #expect(grant["code"] == "x+y&=")
        #expect(grant["client_id"] == "issued")
        #expect(grant["redirect_uri"] == redirect.absoluteString)
        let verifier = try #require(grant["code_verifier"])
        let hash = Data(SHA256.hash(data: Data(verifier.utf8))).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        #expect(hash == fields["code_challenge"])
        #expect(throws: ChatGPTError.invalidCallback) { try next.grant(callback) }
    }
}

extension ChatGPTSignInTests {
    @Test("Reauthorization binds the saved client and rejects denial, duplicate state and a different redirect")
    func reauthorize() throws {
        let flow = ChatGPTAuthorization(hostID: UUID(), redirect: redirect, clientID: "saved")
        let values = parameters(flow.url)
        #expect(values["agent_name_hint"] == nil)
        #expect(values["client_id"] == "saved")
        #expect(values["prompt"] == nil)
        let consent = ChatGPTAuthorization(hostID: UUID(), redirect: redirect, clientID: "saved", requestConsent: true)
        #expect(parameters(consent.url)["prompt"] == "consent")
        let state = try #require(values["state"])
        let callback = redirect.appending(queryItems: [
            .init(name: "state", value: state), .init(name: "code", value: "ok"),
        ])
        #expect(try flow.grant(callback)["client_id"] == "saved")
        for item in [URLQueryItem(name: "state", value: state), .init(name: "client_id", value: "other")] {
            #expect(throws: ChatGPTError.invalidCallback) { try flow.grant(callback.appending(queryItems: [item])) }
        }
        #expect(throws: ChatGPTError.invalidCallback) { try flow.grant(callback.appending(path: "wrong")) }
        #expect(throws: ChatGPTError.denied) {
            try flow.grant(callback.appending(queryItems: [.init(name: "error", value: "access_denied")]))
        }
    }

    @Test("Verify the signature, issuer's key, account audience, nonce and expiry before trusting an identity")
    func identity() async throws {
        let signed = try TestOpenAIIdentity(nonce: "first")
        let http = ProviderTestHTTP { request in
            #expect(request.url?.absoluteString == "https://auth.openai.com/.well-known/jwks.json")
            #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
            return (200, signed.jwks)
        }
        let verified = try await ChatGPTIdentity.verify(signed.token, clientID: "issued", nonce: "first", http: http)
        #expect(verified.sub == "person")
        let forged = try TestOpenAIIdentity(nonce: "first", otherIssuer: true)
        for (token, client, nonce) in [
            (signed.token, "issued", "wrong"), (signed.token, "wrong", "first"), (forged.token, "issued", "first"),
        ] {
            await #expect(throws: ChatGPTError.invalidIdentity) {
                try await ChatGPTIdentity.verify(token, clientID: client, nonce: nonce, http: http)
            }
        }
        let expired = try TestOpenAIIdentity(nonce: "first", expires: 100)
        await #expect(throws: ChatGPTError.invalidIdentity) {
            try await ChatGPTIdentity.verify(
                expired.token, clientID: "issued", nonce: "first", http: ProviderTestHTTP { _ in (200, expired.jwks) })
        }
    }

    @Test("A token with multiple audiences must name this client as the authorized party")
    func audiences() async throws {
        for party in ["issued", "another", nil] {
            let signed = try TestOpenAIIdentity(nonce: "first", extraAudience: "another", authorizedParty: party)
            let http = ProviderTestHTTP { _ in (200, signed.jwks) }
            if party == "issued" {
                let identity = try await ChatGPTIdentity.verify(
                    signed.token, clientID: "issued", nonce: "first", http: http)
                #expect(identity.sub == "person")
            } else {
                await #expect(throws: ChatGPTError.invalidIdentity) {
                    try await ChatGPTIdentity.verify(signed.token, clientID: "issued", nonce: "first", http: http)
                }
            }
        }
    }
}

extension ChatGPTSignInTests {
    @Test("Only the expected loopback host, port, request method and callback path finish sign-in")
    func receiver() throws {
        let flow = ChatGPTAuthorization(hostID: UUID(), redirect: redirect)
        let state = try #require(parameters(flow.url)["state"])
        let target = "/auth/callback?state=\(state)&code=ok&client_id=issued"
        let request = "GET \(target) HTTP/1.1\r\nHost: 127.0.0.1:51113\r\n\r\n"
        let url = try #require(flow.callback(from: request))
        #expect(try flow.grant(url)["code"] == "ok")
        for other in [
            request.replacingOccurrences(of: "127.0.0.1", with: "other.test"),
            request.replacingOccurrences(of: "51113", with: "51114"),
            request.replacingOccurrences(of: "GET", with: "POST"),
            request.replacingOccurrences(of: "/auth", with: "//example.com/auth"),
            request.replacingOccurrences(of: "/auth/callback", with: "/favicon.ico"),
            request.replacingOccurrences(of: state, with: "wrong"),
        ] {
            #expect(flow.callback(from: other) == nil)
        }
    }
}

#if os(macOS)
    extension ChatGPTSignInTests {
        @MainActor
        @Test("The browser handoff starts a real ephemeral loopback receiver and completes without external traffic")
        func loopback() async throws {
            let listener = ChatGPTLoopback()
            let deadline = Task {
                // timing-ok: ends a stuck listener; far past the 13 s a busy Mac has taken
                try await Task.sleep(for: .seconds(60))
                listener.cancel()
            }
            defer { deadline.cancel() }
            let browsers = Mutex<[Task<Void, Never>]>([])
            let (flow, url) = try await listener.authorize(hostID: UUID(), clientID: nil, idTokenHint: nil) { url in
                let fields = parameters(url)
                guard let uri = fields["redirect_uri"], let redirect = URL(string: uri),
                    redirect.host == "127.0.0.1", let port = redirect.port, port > 0,
                    let state = fields["state"]
                else { return false }
                let callback = redirect.appending(queryItems: [
                    .init(name: "code", value: "synthetic"), .init(name: "state", value: state),
                    .init(name: "client_id", value: "issued"),
                ])
                let browser = Task {
                    do {
                        _ = try await URLSession.cleanup.send(URLRequest(url: callback, timeoutInterval: 60))
                    } catch {
                        Issue.record(error, "Local browser callback failed")
                        listener.cancel()
                    }
                }
                browsers.withLock { $0.append(browser) }
                return true
            }
            #expect(try flow.grant(url)["code"] == "synthetic")
            let opened = browsers.withLock { $0 }
            #expect(opened.count == 1)
            for browser in opened { await browser.value }
        }
    }
#endif

extension ChatGPTSignInTests {
    /// The beta differs from a local build by its update feed (`SUFeedURL`), so plan access must not read it.
    @Test("Every build offers plan sign-in, and a saved plan still works after a restart")
    @MainActor func everyBuild() async throws {
        let sources = morseRepository.appendingPathComponent("Packages/MorseKit/Sources")
        let files =
            FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil)?
            .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" } ?? []
        #expect(!files.isEmpty)
        let readers = try files.filter { try String(contentsOf: $0, encoding: .utf8).contains("SUFeedURL") }
        #expect(readers.isEmpty, "MorseKit reads the update feed: \(readers.map(\.lastPathComponent))")

        let test = ProviderFixture()
        let fixture = try ChatGPTFixture()
        let providers = test.reopen(http: ProviderTestHTTP { try fixture.respond($0) })
        #expect(providers.all.contains(.chatGPT(nil)))
        #expect(providers.visibleProviders.contains(.chatGPT(nil)))
        let profile = try await fixture.select(in: providers)
        providers.cleanup.use(.chatGPT(profile.id), model: "active")

        let restored = test.reopen(http: ProviderTestHTTP { try fixture.respond($0) })
        #expect(restored.assistant.selection == ModelSelection(connection: .chatGPT(profile.id), modelID: "active"))
        #expect(restored.cleanup.enabled && restored.cleanup.source == .chatGPT(profile.id))
        #expect(restored.cleanup.forDictation is ChatGPTCleanup)
        #expect(try await restored.assistant.providers.chatGPT.accessToken(for: profile.id) == "access")
    }
}
