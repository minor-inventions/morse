import Foundation

/// A destination, independent of the job using it. API key connections use the same
/// fixed Keychain slots as cleanup. A local connection can only reach this Mac.
public enum ProviderConnection: Hashable, Sendable {
    case openAI
    case anthropic
    case chatGPT(UUID)
    case antigravity
    case claudeCode, codex
    case local(URL), onDevice

    public var name: String {
        switch self {
        case .openAI: CleanupProvider.openAI.name
        case .anthropic: CleanupProvider.anthropic.name
        case .chatGPT: "ChatGPT"
        case .antigravity: "Antigravity"
        case .claudeCode: "Claude Code"
        case .codex: "Codex"
        case .local: "the server on this Mac"
        case .onDevice: "Local"
        }
    }

    var keyAccount: String? {
        switch self {
        case .openAI: CleanupSettings.account(for: .openAIChat, server: OpenAICompatibleCleanup.openAI)
        case .anthropic: CleanupSettings.account(for: .anthropicMessages, server: nil)
        case .onDevice, .local, .chatGPT, .antigravity, .claudeCode, .codex: nil
        }
    }

    /// Only these connections require a pick from the account's own list.
    var requiresCatalog: Bool {
        switch self {
        case .chatGPT, .antigravity, .claudeCode, .codex: true
        case .openAI, .anthropic, .local, .onDevice: false
        }
    }

    static func localURL(_ address: String) -> URL? {
        guard let url = URL(string: address.trimmingCharacters(in: .whitespacesAndNewlines)), isLocalServer(url)
        else { return nil }
        return url
    }

    static func isLocalServer(_ url: URL) -> Bool {
        ["http", "https"].contains(url.scheme?.lowercased() ?? "") && CleanupSettings.isThisMac(url)
            && url.user == nil && url.password == nil && url.query == nil && url.fragment == nil
    }

    static func validateLocal(_ url: URL) throws {
        guard isLocalServer(url) else { throw AssistantError.notSetUp("The assistant's server must be on this Mac.") }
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
    public let antigravity = Antigravity()
    let claudeCode = ClaudeCode()
    let codex = Codex()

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

    public func assistant(for selection: ModelSelection) throws -> any Assistant {
        let model = selection.modelID
        guard !model.isEmpty else { throw AssistantError(CleanupError.noModel) }
        let connection = selection.connection
        switch connection {
        case .onDevice:
            guard model == LocalTextModel.qwen.rawValue, let engine = engine(for: .qwen) else {
                throw AssistantError.notSetUp("Download Qwen3 from Local models in Settings.")
            }
            return AgentAssistant(name: LocalTextModel.qwen.name, client: LocalAgent(engine: engine))
        case .chatGPT(let id):
            return ChatGPTAssistant(name: model, id: id, accounts: chatGPT, http: http)
        case .antigravity:
            return AgentAssistant(name: model, client: antigravity)
        case .codex:
            return CodexAssistant(name: model, client: codex)
        case .claudeCode:
            return AgentAssistant(name: model, client: claudeCode)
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
