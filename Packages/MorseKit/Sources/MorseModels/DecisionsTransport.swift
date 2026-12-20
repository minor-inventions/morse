import Foundation
import MorseModelCore

/// How a decision model's request goes out: one JSON body POSTed with the user's key to the
/// provider they picked, through the session cleanup uses (no cache, no cookies, no
/// redirects), so a run of questions rides one warm connection. The decision questions
/// themselves live in MorseDecide; only the call is here. Never logs a body: it holds the
/// screen and what was said.
public struct DecisionsTransport: Sendable {
    let http: any HTTP
    package let router: OpenRouterCatalog
    private let valid: @Sendable () -> Bool

    public init(http: any HTTP = URLSession.cleanup) {
        self.http = http
        router = OpenRouterCatalog(http: http)
        valid = { true }
    }

    init(providers: ModelProviders, valid: @escaping @Sendable () -> Bool) {
        self.valid = valid
        http = providers.http
        router = providers.router
    }

    /// The reply's status and body. Throws `URLError` when nothing came back.
    public func post(_ url: URL, key: String, body: Data, timeout: TimeInterval) async throws -> (Int, Data) {
        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.httpBody = body
        guard valid(), !Task.isCancelled else { throw CancellationError() }
        let (data, response) = try await http.send(request)
        return (response.statusCode, data)
    }

    /// Opens the connection to `url`'s host ahead of the first question (`Warmup`).
    public func warm(_ url: URL) async {
        await Warmup.connect(to: url, http: http)
    }
}
