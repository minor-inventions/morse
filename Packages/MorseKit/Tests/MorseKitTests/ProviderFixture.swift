import Foundation
import Synchronization
import Testing

@testable import MorseModels

final class ProviderTestKeys: KeyStore, Sendable {
    private let values = Mutex<[String: String]>([:])

    var accounts: [String] { values.withLock { $0.keys.sorted() } }
    func key(for account: String) -> String? { values.withLock { $0[account] } }
    func setKey(_ key: String?, for account: String) throws { values.withLock { $0[account] = key } }
}

/// Each test gets its own preferences and in-memory credentials. Reopen to test a relaunch.
final class ProviderFixture {
    private let domain = "morse-providers-\(UUID())"
    let defaults: UserDefaults
    let keys = ProviderTestKeys()
    @MainActor lazy var providers = reopen()

    init() { defaults = UserDefaults(suiteName: domain)! }
    deinit { defaults.removePersistentDomain(forName: domain) }

    @MainActor func reopen(
        http: any HTTP = ProviderTestHTTP { _ in
            Issue.record("Unexpected provider request")
            throw URLError(.badURL)
        }
    ) -> ProviderSettings {
        ProviderSettings(defaults: defaults, keys: keys, http: http)
    }
}

/// An in-memory provider. All tests use synthetic credentials.
struct ProviderTestHTTP: HTTP {
    let respond: @Sendable (URLRequest) throws -> (Int, String)

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (status, text) = try respond(request)
        return (
            Data(text.utf8),
            HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        )
    }
}
