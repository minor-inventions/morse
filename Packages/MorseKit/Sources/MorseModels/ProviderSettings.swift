import Foundation
import Observation

/// A settings row. The two shared APIs have exactly one credential each.
public enum ProviderItem: Hashable, Sendable {
    case api(CleanupProvider), chatGPT(UUID?), local, onDevice

    public var name: String {
        switch self {
        case .api(let provider):
            if provider == .openAI || provider == .anthropic { return provider.name + " API" }
            return provider.name
        case .chatGPT: return "ChatGPT"
        case .local: return "Local server"
        case .onDevice: return "Local"
        }
    }

    public var cloud: AssistantSettings.Cloud? {
        switch self {
        case .api(.openAI): .openAI
        case .api(.anthropic): .anthropic
        case .chatGPT: .chatGPT
        default: nil
        }
    }
}

extension ProviderConnection {
    public var item: ProviderItem {
        switch self {
        case .openAI: .api(.openAI)
        case .anthropic: .api(.anthropic)
        case .chatGPT(let id): .chatGPT(id)
        case .local: .local
        case .onDevice: .onDevice
        }
    }

    var slot: String? {
        if case .chatGPT(let id) = self { return "chatGPT.\(id.uuidString)" }
        return item.cloud?.rawValue
    }
}

extension ProviderSettings {
    /// Cleanup or the assistant runs on the downloaded model.
    public var usesDownloadedText: Bool {
        let cleansLocally = cleanup.enabled && cleanup.source == .onDevice
        return (cleansLocally && LocalTextModel(rawValue: cleanup.model) == .downloaded)
            || assistant.selectedItem == .onDevice
    }
}

extension AssistantSettings {
    public func model(for connection: ProviderConnection) -> String {
        if connection == .onDevice { return LocalTextModel.downloaded.rawValue }
        guard let slot = connection.slot else { return localModel }
        return cloudModels[slot] ?? connection.item.cloud?.suggestedModel ?? ""
    }

    public var selectedItem: ProviderItem? {
        if brain == .off { return nil }
        if brain == .local { return .local }
        if brain == .onDevice { return .onDevice }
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
    /// A problem to show beside a provider: "Model unavailable", "Server unavailable".
    var issues: [ProviderItem: String] = [:]
    let defaults: UserDefaults
    private var rejected: Set<String> = []
    var requests: [ProviderItem: UUID] = [:]

    /// Ask and cleanup must share one Keychain and one preferences domain.
    public init(
        defaults: UserDefaults, keys: any KeyStore,
        localText: (any LocalTextEngine)? = nil,
        http: any HTTP = URLSession.cleanup  // network-ok: Reuses the assistant's HTTP client.
    ) {
        self.defaults = defaults
        assistant = AssistantSettings(defaults: defaults, keys: keys, http: http, localText: localText)
        cleanup = CleanupSettings(defaults: defaults, keys: keys, providers: assistant.providers)
        assistant.onAccountChange = { [weak self] in self?.accountChanged($0) }
    }

    public var all: [ProviderItem] {
        let plans: [ProviderItem] = assistant.chatGPTIDs.map { .chatGPT($0) } + [.chatGPT(nil)]
        return plans + CleanupProvider.all.map(ProviderItem.api)
            + [.local]
    }

    public func profile(_ item: ProviderItem) -> ChatGPTAccount? {
        guard case .chatGPT(let id?) = item else { return nil }
        _ = assistant.profileRevision
        return ChatGPTAccounts.savedProfile(id, keys: assistant.keys)
    }

    public func connection(_ item: ProviderItem) -> ProviderConnection? {
        switch item {
        case .chatGPT(let id?): return .chatGPT(id)
        case .onDevice: return .onDevice
        case .local: return Self.local(assistant.localAddress)
        default: return item.cloud?.apiConnection
        }
    }

    public static func local(_ address: String) -> ProviderConnection? {
        ProviderConnection.localURL(address).map(ProviderConnection.local)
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
        if cleanup.enabled && cleanup.source == item {
            tasks.append("Cleanup")
        }
        return tasks
    }

    public func problem(_ item: ProviderItem, checkingAssistant: Bool = true) -> String? {
        if let key = account(item), rejected.contains(key) { return "Key rejected" }
        if case .chatGPT(let id?) = item {
            switch profile(.chatGPT(id))?.status {
            case nil, .signedOut, .denied: return "Sign in again"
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
        if item == .local && assistant.brain == .local && connection(item) == nil { return "Server unavailable" }
        if checkingAssistant && item == assistant.selectedItem && assistant.selection == nil { return "Choose a model" }
        if checkingAssistant, let source = connection(item), source.requiresCatalog, let models = catalogs[source],
            !assistant.model(for: source).isEmpty, !models.contains(where: { $0.id == assistant.model(for: source) })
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
        if item == .onDevice || (item == .local && assistant.hasLocalChoice) { return "On this Mac" }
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
        rejected.remove(key)
        for affected in all where account(affected) == key {
            requests[affected] = nil
            issues[affected] = nil
            if let source = connection(affected) { catalogs[source] = nil }
        }
        if case .api = item { cleanup.credentialChanged(key) }
        assistant.credentialChanged(key)
    }

    public func answerFailed(_ error: AssistantError, for revision: Int) {
        guard assistant.selectionRevision == revision else { return }
        guard let item = assistant.selectedItem else { return }
        if error == .badKey { rejectKey(item) }
        if error == .badModel {
            requests[item] = nil
            if let selected = assistant.selection, selected.connection.requiresCatalog {
                catalogs[selected.connection]?.removeAll { $0.id == selected.modelID }
            }
            issues[item] = "Model unavailable"
        }
        if item == .local && (error == .unreachable || error == .offline) {
            issues[item] = "Server unavailable"
        }
    }

    public func rejectKey(_ item: ProviderItem) {
        if let key = account(item) { rejected.insert(key) }
    }

    public func canUse(_ provider: CleanupProvider) -> Bool {
        let item = ProviderItem.api(provider)
        guard let key = account(item), !rejected.contains(key) else { return false }
        return !cleanup.needsKey(for: provider) || hasKey(item)
    }

    /// Resolve credentials once per menu group. Catalogs can contain hundreds of models.
    public func assistantOptions(_ item: ProviderItem) -> [ModelSelection] {
        guard let source = connection(item) else { return [] }
        var ids = [assistant.model(for: source)]
        if case .api(let provider) = item { ids += provider.models.map(\.id) }
        if let models = catalogs[source] {
            if source.requiresCatalog { ids = [] }
            ids += models.map(\.id)
        }
        var seen = Set<String>()
        let choices = ids.compactMap { id -> ModelSelection? in
            let choice = ModelSelection(connection: source, modelID: id)
            return !choice.modelID.isEmpty && seen.insert(choice.modelID).inserted ? choice : nil
        }
        guard let first = choices.first, canUse(first) else { return [] }
        return choices
    }

    public func canUse(_ choice: ModelSelection) -> Bool {
        let source = choice.connection
        guard !choice.modelID.isEmpty else { return false }
        switch source {
        case .local(let url): return ProviderConnection.isLocalServer(url)
        case .onDevice:
            return LocalTextModel(rawValue: choice.modelID) == .downloaded
                && assistant.providers.engine(for: .downloaded) != nil
        case .openAI: return canUse(.openAI)
        case .anthropic: return canUse(.anthropic)
        case .chatGPT:
            guard profile(source.item)?.status == .ready else { return false }
        }
        if let models = catalogs[source] { return models.contains { $0.id == choice.modelID } }
        return assistant.model(for: source) == choice.modelID
    }

    @discardableResult
    public func select(_ choice: ModelSelection) -> Bool {
        guard canUse(choice) else { return false }
        if assistant.selection != choice {
            issues[choice.connection.item] = nil
            let item = choice.connection.item
            let account = profile(item)
            if case .chatGPT = item, account?.status != .ready { return false }
            assistant.apply(choice, cloud: item.cloud, profile: account)
        }
        return true
    }

    /// Discovery is explicit. A stale request cannot overwrite a newer catalog or a replaced credential.
    public func load(_ source: ProviderConnection) async throws {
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
                && !list.contains { $0.id == assistant.cloudModel }
            if removed { assistant.cloudModel = "" }
            issues[item] = removed ? "Model unavailable" : nil
            checkCleanupCatalog(source, list: list)
        } catch {
            guard !Task.isCancelled, requests[item] == token, !(error is CancellationError) else {
                throw CancellationError()
            }
            guard connection(item) == source else { throw error }
            switch error {
            case AssistantError.badKey: rejectKey(item)
            default: issues[item] = item == .local ? "Server unavailable" : "Can’t check right now"
            }
            throw error
        }
    }

    private func accountChanged(_ profile: ChatGPTAccount) {
        let source = ProviderConnection.chatGPT(profile.id)
        requests[source.item] = nil
        catalogs[source] = nil
        issues[source.item] = nil
        if let slot = source.slot { cleanup.credentialChanged(slot) }
        if profile.status == .signedOut, cleanup.source == source.item { cleanup.enabled = false }
    }
}

extension ProviderSettings {
    public var configured: [ProviderItem] {
        all.filter { item in
            if item == .local { return assistant.hasLocalChoice }
            if item == .onDevice || item == .chatGPT(nil) { return false }
            if case .chatGPT = item { return true }
            if case .api(let provider) = item, provider.editableAddress {
                // Keys are scoped to a host. An optional localhost key doesn't
                // mean every suggested port on that host is configured.
                return cleanup.hasServer(provider)
            }
            return hasKey(item) || !usedFor(item).isEmpty
        }
    }
}
