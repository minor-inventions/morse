import Foundation
import Synchronization
import Testing

@testable import MorseModels

final class ProviderTestKeys: KeyStore, Sendable {
    private let values = Mutex<[String: String]>([:])

    enum Trouble { case none, wontGive, locked, readOnly }
    /// The Keychain can name an item and not give it, not answer at all, or refuse a change.
    let trouble = Mutex(Trouble.none)
    /// How often it's been asked for anything.
    let reads = Mutex(0)

    var accounts: [String] { values.withLock { $0.keys.sorted() } }
    private func saved(_ account: String) -> String? {
        reads.withLock { $0 += 1 }
        return values.withLock { $0[account] }
    }
    func key(for account: String) -> String? {
        let key = saved(account)
        return [.wontGive, .locked].contains(trouble.withLock { $0 }) ? nil : key
    }
    func contains(_ account: String) -> Bool { saved(account) != nil && trouble.withLock { $0 } != .locked }
    func isMissing(_ account: String) -> Bool { saved(account) == nil && trouble.withLock { $0 } != .locked }
    func setKey(_ key: String?, for account: String) throws {
        guard trouble.withLock({ $0 }) != .readOnly else { throw URLError(.noPermissionsToReadFile) }
        values.withLock { $0[account] = key }
    }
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
