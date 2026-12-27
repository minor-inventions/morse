import Foundation
import MorseModelCore
import Synchronization

/// A destination, independent of the job using it. API key connections use the same
/// fixed Keychain slots as cleanup.
public enum ProviderConnection: Hashable, Sendable {
    case api(CleanupProvider)
    case chatGPT(UUID)
    case claudeCLI

    public static let openAI = Self.api(.openAI)
    public static let anthropic = Self.api(.anthropic)
    public static let openRouter = Self.api(.openRouter)

    public var name: String {
        switch self {
        case .api(let provider): provider.name
        case .chatGPT: "ChatGPT"
        case .claudeCLI: "Claude Code"
        }
    }

    var keyAccount: String? {
        guard case .api(let provider) = self else { return nil }
        return provider.keyAccount
    }

    public var usesPublicCatalog: Bool {
        if case .api(let preset) = self { return preset.catalog == .openRouter }
        return false
    }

    package var requiresCatalog: Bool {
        switch self {
        case .chatGPT, .claudeCLI: true
        case .api: usesPublicCatalog
        }
    }
}

/// A job chooses its own destination and model. Providers look up the credential when needed.
public struct ModelSelection: Hashable, Sendable {
    public let connection: ProviderConnection
    public let modelID: String

    var catalogEfforts: [ThinkingEffort] = []

    public init(connection: ProviderConnection, modelID: String) {
        self.connection = connection
        self.modelID = modelID.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// Rejection applies to the shared key, including presets on the same host.
/// Keep the Keychain item visible for repair, but don't send it again.
final class ProviderCredentials: KeyStore {
    private let store: any KeyStore
    private struct State {
        var rejected = false
        var generation = 0
    }
    private let accounts = Mutex<[String: State]>([:])

    init(_ store: any KeyStore) { self.store = store }

    var isSharedAcrossProcesses: Bool { store.isSharedAcrossProcesses }
    func contains(_ account: String) -> Bool { store.contains(account) }
    func key(for account: String) -> String? { isRejected(account) ? nil : store.key(for: account) }
    func isRejected(_ account: String) -> Bool { accounts.withLock { $0[account]?.rejected == true } }
    func generation(_ account: String) -> Int { accounts.withLock { $0[account]?.generation ?? 0 } }
    func reject(_ account: String) { invalidate(account, rejected: true) }

    private func invalidate(_ account: String, rejected: Bool) {
        accounts.withLock {
            $0[account, default: State()].generation += 1
            $0[account]?.rejected = rejected
        }
    }

    func setKey(_ key: String?, for account: String) throws {
        try store.setKey(key, for: account)
        invalidate(account, rejected: false)
    }
}

/// Resolves a specific selection. No global active provider, conversation or tool permissions.
public struct ModelProviders: Sendable {
    let localText: (any LocalTextEngine)?
    let keys: any KeyStore
    let http: any HTTP
    let router: OpenRouterCatalog
    public let chatGPT: ChatGPTAccounts
    var claudeCLI: ClaudeCLI?

    public init(
        keys: any KeyStore = Keychain(), http: any HTTP = URLSession.cleanup,
        localText: (any LocalTextEngine)? = nil,
        accountChanged: @escaping @MainActor @Sendable (ChatGPTAccount) -> Void = { _ in }
    ) {
        self.localText = localText
        self.keys = keys
        self.http = http
        router = OpenRouterCatalog(http: http)
        chatGPT = ChatGPTAccounts(keys: keys, http: http, changed: accountChanged)
    }

    func apiKey(for connection: ProviderConnection) throws -> String {
        guard let key = connection.keyAccount.flatMap(keys.key), !key.isEmpty else {
            throw AssistantError(CleanupError.noKey)
        }
        return key
    }
}
