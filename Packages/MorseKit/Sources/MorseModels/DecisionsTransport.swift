import Foundation

/// How a decision model's request goes out: one JSON body POSTed with the user's key to the
/// provider they picked, through the session cleanup uses (no cache, no cookies, no
/// redirects), so a run of questions rides one warm connection. The decision questions
/// themselves live in MorseDecide; only the call is here. Never logs a body: it holds the
/// screen and what was said.
public struct DecisionsTransport: Sendable {
    let http: any HTTP

    public init(http: any HTTP = URLSession.cleanup) {
        self.http = http
    }

    /// The reply's status and body. Throws `URLError` when nothing came back.
    public func post(_ url: URL, key: String, body: Data, timeout: TimeInterval) async throws -> (Int, Data) {
        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.httpBody = body
        let (data, response) = try await http.send(request)
        return (response.statusCode, data)
    }

    /// Opens the connection to `url`'s host ahead of the first question (`Warmup`).
    public func warm(_ url: URL) async {
        await Warmup.connect(to: url, http: http)
    }
}

extension CleanupProvider {
    /// The Keychain item holding this provider's key. Cleanup, the assistant and the
    /// decision model share it, so a key is saved once.
    public var keyAccount: String? {
        CleanupSettings.account(for: api, server: address)
    }
}
