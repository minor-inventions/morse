import Foundation
import MorseModelCore
import Observation

/// A settings row. Fixed APIs have exactly one credential each.
public enum ProviderItem: Hashable, Sendable {
    case api(CleanupProvider), chatGPT(UUID?), claudeCLI, onDevice

    public var name: String {
        switch self {
        case .api(let provider):
            if provider == .openAI || provider == .anthropic { return provider.name + " API" }
            return provider.name
        case .chatGPT: return "ChatGPT"
        case .claudeCLI: return ProviderConnection.claudeCLI.name
        case .onDevice: return "Local"
        }
    }

    public func supportsModel(_ operation: ProviderModel.Operation) -> Bool {
        switch self {
        case .api(let provider):
            switch operation {
            case .cleanup: true
            case .assistant: provider.assistant != nil
            case .decisions: provider.decisions != nil
            }
        case .chatGPT: operation != .decisions
        case .claudeCLI: operation == .assistant
        case .onDevice: operation == .cleanup
        }
    }

    public var cloud: AssistantSettings.Cloud? {
        switch self {
        case .api(let provider): provider.assistant
        case .chatGPT: .chatGPT
        case .claudeCLI: .claudeCLI
        default: nil
        }
    }
}

extension ProviderConnection {
    public var item: ProviderItem {
        switch self {
        case .api(let provider): .api(provider)
        case .chatGPT(let id): .chatGPT(id)
        case .claudeCLI: .claudeCLI
        }
    }

    var slot: String {
        if case .chatGPT(let id) = self { return "chatGPT.\(id.uuidString)" }
        return item.cloud?.rawValue ?? name
    }
}

extension ProviderSettings {
    /// Cleanup runs on the downloaded model.
    public var usesDownloadedText: Bool {
        let cleansLocally = cleanup.enabled && cleanup.source == .onDevice
        return cleansLocally && LocalTextModel(rawValue: cleanup.model) == .downloaded
    }
}

extension AssistantSettings {
    public func model(for connection: ProviderConnection) -> String {
        cloudModels[connection.slot] ?? connection.item.cloud?.suggestedModel ?? ""
    }

    public var selectedItem: ProviderItem? {
        if brain == .off { return nil }
        return connection?.item ?? chatGPTID.map { .chatGPT($0) }
    }
}

@Observable
@MainActor
public final class ProviderSettings {
    public let assistant: AssistantSettings
    public let cleanup: CleanupSettings
    public var credentialRevision: Int { assistant.keysChanged + assistant.profileRevision }
    public internal(set) var catalogs: [ProviderConnection: [ProviderModel]] = [:]
    private var judgments: [ProviderConnection: [ProviderModel]] = [:]
    private var judgmentRequests: [ProviderConnection: UUID] = [:]
    /// A problem to show beside a provider: "Model unavailable", "Can’t check right now".
    var issues: [ProviderItem: String] = [:]
    let defaults: UserDefaults
    private let credentials: ProviderCredentials
    var requests: [ProviderItem: UUID] = [:]

    /// Ask and cleanup must share one Keychain and one preferences domain.
    public init(
        defaults: UserDefaults, keys: any KeyStore,
        localText: (any LocalTextEngine)? = nil,
        http: any HTTP = URLSession.cleanup  // network-ok: Reuses the assistant's HTTP client.
    ) {
        self.defaults = defaults
        credentials = ProviderCredentials(keys)
        assistant = AssistantSettings(defaults: defaults, keys: credentials, http: http, localText: localText)
        cleanup = CleanupSettings(defaults: defaults, keys: credentials, providers: assistant.providers)
        assistant.onAccountChange = { [weak self] in self?.accountChanged($0) }
    }

    public var all: [ProviderItem] {
        let plans: [ProviderItem] = assistant.chatGPTIDs.map { .chatGPT($0) } + [.chatGPT(nil)]
        let cli: [ProviderItem] = assistant.claudeCodePath == nil ? [] : [.claudeCLI]
        return plans + CleanupProvider.all.map(ProviderItem.api) + cli
    }

    public func profile(_ item: ProviderItem) -> ChatGPTAccount? {
        guard case .chatGPT(let id?) = item else { return nil }
        _ = assistant.profileRevision
        return ChatGPTAccounts.savedProfile(id, keys: assistant.keys)
    }

    public func connection(_ item: ProviderItem) -> ProviderConnection? {
        switch item {
        case .chatGPT(let id?): return .chatGPT(id)
        case .claudeCLI: return assistant.claudeCodePath == nil ? nil : .claudeCLI
        default: return item.cloud?.apiConnection
        }
    }

    func account(_ item: ProviderItem) -> String? {
        switch item {
        case .api(let provider): return cleanup.account(for: provider)
        default: return nil
        }
    }

    /// The Keychain item `item`'s key is saved under, if it has one: what tells whether two
    /// rows share a key.
    public func keyAccount(for item: ProviderItem) -> String? { account(item) }

    public func hasKey(_ item: ProviderItem) -> Bool {
        _ = assistant.keysChanged
        return account(item).map(assistant.keys.contains) ?? false
    }

    public func usedFor(_ item: ProviderItem) -> [String] {
        var tasks: [String] = []
        if assistant.selectedItem == item {
            tasks.append("Assistant")
        }
        if assistant.isOn, assistant.liveEnabled, item == .api(assistant.liveModel.provider) {
            tasks.append("Live Mode")
        }
        if cleanup.enabled && cleanup.source == item {
            tasks.append("Cleanup")
        }
        return tasks
    }

    public func problem(_ item: ProviderItem, checkingAssistant: Bool = true) -> String? {
        _ = assistant.keysChanged
        if let key = account(item), credentials.isRejected(key) { return "Key rejected" }
        if case .chatGPT(let id?) = item {
            switch profile(.chatGPT(id))?.status {
            // With its Keychain item gone, the account can't sign in again: another one can take over.
            case nil: return "Choose a model"
            case .signedOut, .denied: return "Sign in again"
            case .limited: return "Plan limit reached"
            case .needsPermission: return "Enable plan access"
            case .ready: break
            }
        }
        if checkingAssistant, let issue = issues[item] { return issue }
        if case .api(let provider) = item, provider.editableAddress, cleanup.enabled,
            cleanup.provider == provider, cleanup.server == nil
        {
            return "Server unavailable"
        }
        if checkingAssistant && item == assistant.selectedItem && assistant.selection == nil { return "Choose a model" }
        if checkingAssistant, let source = connection(item), source.requiresCatalog, let models = catalogs[source],
            !assistant.model(for: source).isEmpty,
            !models.contains(where: { $0.id == assistant.model(for: source) && $0.supports(.assistant) })
        {
            return "Model unavailable"
        }
        if account(item) != nil && !hasKey(item) && !usedFor(item).isEmpty {
            if case .api(let provider) = item, !cleanup.needsKey(for: provider) { return nil }
            return "Not connected"
        }
        return nil
    }

    public func status(_ item: ProviderItem) -> String {
        if let problem = problem(item) { return problem }
        if item == .onDevice { return "On this Mac" }
        if item == .claudeCLI && catalogs[.claudeCLI] != nil { return "Models loaded" }
        if case .chatGPT(let id?) = item, profile(.chatGPT(id))?.status == .ready { return "Signed in" }
        if hasKey(item) { return "Key saved" }
        if case .api(let provider) = item, !cleanup.needsKey(for: provider) { return "On this Mac" }
        return "Not connected"
    }

    public func saveKey(_ value: String?, for item: ProviderItem) throws {
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let key = account(item), trimmed != "" else { throw CleanupError.badAddress }
        try assistant.keys.setKey(trimmed, for: key)
        if trimmed != nil, case .api(let server) = item, server.editableAddress, !cleanup.hasServer(server) {
            cleanup.setAddress(cleanup.address(for: server), for: server)
        }
        for affected in all where account(affected) == key {
            requests[affected] = nil
            issues[affected] = nil
            if let source = connection(affected) {
                catalogs[source] = nil
                judgments[source] = nil
                judgmentRequests[source] = nil
            }
        }
        if case .api = item { cleanup.credentialChanged(key) }
        assistant.credentialChanged(key)
    }

    public func rejectKey(_ item: ProviderItem) {
        guard let key = account(item), !credentials.isRejected(key) else { return }
        credentials.reject(key)
        cleanup.credentialChanged(key)
        assistant.credentialChanged(key)
    }

    /// Keep a running gate on its original account. Never rebind a pending step
    /// to a replacement credential, even if the same key has been saved again.
    package func decisionConnection(_ provider: ProviderPreset) -> (String, DecisionsTransport)? {
        guard provider.decisions != nil, let account = provider.keyAccount,
            let key = credentials.key(for: account), !key.isEmpty
        else { return nil }
        let generation = credentials.generation(account)
        let transport = DecisionsTransport(providers: assistant.providers) { [credentials] in
            credentials.generation(account) == generation
        }
        return (key, transport)
    }

    public func canUse(_ provider: CleanupProvider) -> Bool {
        let item = ProviderItem.api(provider)
        _ = assistant.keysChanged
        guard let key = account(item), !credentials.isRejected(key) else { return false }
        return !cleanup.needsKey(for: provider) || hasKey(item)
    }

    public func hasCatalog(_ source: ProviderConnection, for operation: ProviderModel.Operation) -> Bool {
        operation == .decisions ? judgments[source] != nil : catalogs[source] != nil
    }

    public func models(_ source: ProviderConnection, for operation: ProviderModel.Operation) -> [ProviderModel] {
        guard source.item.supportsModel(operation) else { return [] }
        let list = operation == .decisions ? judgments[source] : catalogs[source]
        return list?.filter { $0.supports(operation) } ?? []
    }

    /// Resolve credentials once per menu group. Catalogs can contain hundreds of models.
    public func assistantOptions(_ item: ProviderItem) -> [ModelSelection] {
        guard let source = connection(item) else { return [] }
        if source.requiresCatalog, catalogs[source] != nil {
            let rows = models(source, for: .assistant)
            guard let first = rows.first, canUse(ModelSelection(connection: source, modelID: first.id)) else {
                return []
            }
            return rows.map { row in
                var choice = ModelSelection(connection: source, modelID: row.id)
                choice.catalogEfforts = row.efforts
                return choice
            }
        }
        var ids = [assistant.model(for: source)]
        if case .api(let provider) = item { ids += provider.models.map(\.id) }
        if let models = catalogs[source] {
            ids += models.filter { $0.supports(.assistant) }.map(\.id)
        }
        var seen = Set<String>()
        let choices = ids.compactMap { id -> ModelSelection? in
            let choice = assistant.modelSelection(source, id: id)
            return !choice.modelID.isEmpty && seen.insert(choice.modelID).inserted ? choice : nil
        }
        guard let first = choices.first, canUse(first) else { return [] }
        return choices
    }

    public func selection(_ source: ProviderConnection, model: String) -> ModelSelection {
        var choice = assistant.modelSelection(source, id: model)
        if let row = catalogs[source]?.first(where: { $0.id == choice.modelID }) {
            choice.catalogEfforts = row.efforts
        }
        return choice
    }

    public func canUse(_ choice: ModelSelection) -> Bool {
        let source = choice.connection
        guard source.item.supportsModel(.assistant), !choice.modelID.isEmpty else { return false }
        switch source {
        case .claudeCLI:
            guard assistant.claudeCodePath != nil, catalogs[source] != nil else { return false }
        case .api(let provider):
            guard canUse(provider) else { return false }
        case .chatGPT:
            guard profile(source.item)?.status == .ready else { return false }
        }
        return eligible(source, id: choice.modelID, for: .assistant, saved: assistant.model(for: source))
    }

    func eligible(
        _ source: ProviderConnection, id: String, for operation: ProviderModel.Operation,
        saved: @autoclosure () -> String
    ) -> Bool {
        guard source.requiresCatalog else { return true }
        guard let models = catalogs[source] else { return saved() == id }
        return models.contains { $0.id == id && $0.supports(operation) }
    }

    @discardableResult
    public func select(_ choice: ModelSelection) -> Bool {
        guard canUse(choice) else { return false }
        let choice = selection(choice.connection, model: choice.modelID)
        if assistant.selection != choice {
            issues[choice.connection.item] = nil
            let item = choice.connection.item
            let account = profile(item)
            if case .chatGPT = item, account?.status != .ready { return false }
            assistant.apply(choice, profile: account)
        }
        return true
    }

    public var claudeSignInMethod: String? {
        catalogs[.claudeCLI] == nil ? nil : assistant.providers.claudeCLI?.signInMethod
    }

    /// Discovery is explicit. A stale request cannot overwrite a newer catalog or a replaced credential.
    public func load(_ source: ProviderConnection, for operation: ProviderModel.Operation = .assistant) async throws {
        guard source != .claudeCLI || source.item.supportsModel(operation) else { throw AssistantError.badModel }
        if operation == .decisions {
            guard source.usesPublicCatalog, source.item.supportsModel(operation),
                case .api(let preset) = source, canUse(preset)
            else { throw AssistantError.badModel }
            let token = UUID()
            judgmentRequests[source] = token
            let list = try await assistant.providers.router.models(for: operation, refresh: true)
            guard judgmentRequests[source] == token, canUse(preset) else { throw CancellationError() }
            judgments[source] = list
            return
        }
        try await load(source) { try await assistant.providers.models(for: source) }
    }

    func load(_ source: ProviderConnection, fetch: @MainActor () async throws -> [ProviderModel]) async throws {
        let item = source.item
        let revision = assistant.selectionRevision
        let token = UUID()
        requests[item] = token
        do {
            let list = try await fetch()
            try Task.checkCancellation()
            guard requests[item] == token else { throw CancellationError() }
            catalogs[source] = list
            guard connection(item) == source else { return }
            // Only a successful account catalog can confirm that a saved model was retired.
            let removed =
                revision == assistant.selectionRevision && source.requiresCatalog
                && assistant.connection == source && !assistant.cloudModel.isEmpty
                && !list.contains { $0.id == assistant.cloudModel && $0.supports(.assistant) }
            if source.usesPublicCatalog, !removed, !assistant.model(for: source).isEmpty {
                assistant.rememberEfforts(selection(source, model: assistant.model(for: source)))
            }
            if removed { assistant.cloudModel = "" }
            issues[item] = removed ? "Model unavailable" : nil
            checkCleanupCatalog(source, list: list)
        } catch {
            guard !Task.isCancelled, requests[item] == token, !(error is CancellationError) else {
                throw CancellationError()
            }
            guard connection(item) == source else { throw error }
            // A failed CLI refresh cannot keep offering a stale sign-in method.
            if source == .claudeCLI { catalogs[source] = nil }
            switch error {
            case AssistantError.badKey: rejectKey(item)
            default: issues[item] = "Can’t check right now"
            }
            throw error
        }
    }

    private func accountChanged(_ profile: ChatGPTAccount) {
        let source = ProviderConnection.chatGPT(profile.id)
        requests[source.item] = nil
        catalogs[source] = nil
        issues[source.item] = nil
        cleanup.credentialChanged(source.slot)
        if profile.status == .signedOut, cleanup.source == source.item { cleanup.enabled = false }
    }
}
