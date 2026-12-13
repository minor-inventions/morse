import Foundation

/// A destination, independent of the job using it. API key connections use the same
/// fixed Keychain slots as cleanup. A local connection can only reach this Mac.
public enum ProviderConnection: Hashable, Codable, Sendable {
    case openAI
    case anthropic
    case local(URL)

    public var name: String {
        switch self {
        case .openAI: CleanupProvider.openAI.name
        case .anthropic: CleanupProvider.anthropic.name
        case .local: "the server on this Mac"
        }
    }

    var keyAccount: String? {
        switch self {
        case .openAI: CleanupSettings.account(for: .openAIChat, server: OpenAICompatibleCleanup.openAI)
        case .anthropic: CleanupSettings.account(for: .anthropicMessages, server: nil)
        case .local: nil
        }
    }

    static func isLocalServer(_ url: URL) -> Bool {
        ["http", "https"].contains(url.scheme?.lowercased() ?? "") && CleanupSettings.isThisMac(url)
            && url.user == nil && url.password == nil && url.query == nil && url.fragment == nil
    }

    static func validateLocal(_ url: URL) throws {
        guard isLocalServer(url) else { throw AssistantError.notSetUp("The assistant's server must be on this Mac.") }
    }
}

/// One choice per job. Safe to save without giving the job a copy of a credential.
public struct ModelSelection: Hashable, Codable, Sendable {
    public let connection: ProviderConnection
    public let modelID: String

    public init(connection: ProviderConnection, modelID: String) {
        self.connection = connection
        self.modelID = modelID.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// Resolves a specific selection. No global active provider, conversation or tool permissions.
public struct ModelProviders: Sendable {
    let keys: any KeyStore
    let http: any HTTP

    public init(keys: any KeyStore = Keychain(), http: any HTTP = URLSession.cleanup) {
        self.keys = keys
        self.http = http
    }

    func apiKey(for connection: ProviderConnection) throws -> String {
        guard let key = connection.keyAccount.flatMap(keys.key), !key.isEmpty else {
            throw AssistantError(CleanupError.noKey)
        }
        return key
    }

    public func assistant(for selection: ModelSelection) throws -> any Assistant {
        let model = selection.modelID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !model.isEmpty else { throw AssistantError(CleanupError.noModel) }
        let connection = selection.connection
        switch connection {
        case .local(let server):
            try ProviderConnection.validateLocal(server)
            return OpenAICompatibleAssistant(
                baseURL: server, model: model, key: nil, provider: connection.name, http: http)
        case .openAI:
            return try OpenAICompatibleAssistant(
                baseURL: OpenAICompatibleCleanup.openAI, model: model, key: apiKey(for: connection),
                provider: connection.name, reasoningEffort: CleanupProvider.openAI.model(model)?.reasoningEffort,
                http: http)
        case .anthropic:
            return try AnthropicAssistant(model: model, key: apiKey(for: connection), http: http)
        }
    }
}
