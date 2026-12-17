import Foundation

/// A destination, independent of the job using it. API key connections use the same
/// fixed Keychain slots as cleanup.
public enum ProviderConnection: Hashable, Sendable {
    case openAI
    case anthropic
    case chatGPT(UUID)

    public var name: String {
        switch self {
        case .openAI: CleanupProvider.openAI.name
        case .anthropic: CleanupProvider.anthropic.name
        case .chatGPT: "ChatGPT"
        }
    }

    var keyAccount: String? {
        switch self {
        case .openAI: CleanupSettings.account(for: .openAIChat, server: OpenAICompatibleCleanup.openAI)
        case .anthropic: CleanupSettings.account(for: .anthropicMessages, server: nil)
        case .chatGPT: nil
        }
    }

    /// Only these connections require a pick from the account's own list.
    var requiresCatalog: Bool {
        switch self {
        case .chatGPT: true
        case .openAI, .anthropic: false
        }
    }
}

/// A job chooses its own destination and model. Providers look up the credential when needed.
public struct ModelSelection: Hashable, Sendable {
    public let connection: ProviderConnection
    public let modelID: String

    public init(connection: ProviderConnection, modelID: String) {
        self.connection = connection
        self.modelID = modelID.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// Resolves a specific selection. No global active provider, conversation or tool permissions.
public struct ModelProviders: Sendable {
    let appleText = LocalTextModel.makeAppleEngine()
    let localText: (any LocalTextEngine)?
    let keys: any KeyStore
    let http: any HTTP
    public let chatGPT: ChatGPTAccounts

    public init(
        keys: any KeyStore = Keychain(), http: any HTTP = URLSession.cleanup,
        localText: (any LocalTextEngine)? = nil,
        accountChanged: @escaping @MainActor @Sendable (ChatGPTAccount) -> Void = { _ in }
    ) {
        self.localText = localText
        self.keys = keys
        self.http = http
        chatGPT = ChatGPTAccounts(keys: keys, http: http, changed: accountChanged)
    }

    func apiKey(for connection: ProviderConnection) throws -> String {
        guard let key = connection.keyAccount.flatMap(keys.key), !key.isEmpty else {
            throw AssistantError(CleanupError.noKey)
        }
        return key
    }
}
