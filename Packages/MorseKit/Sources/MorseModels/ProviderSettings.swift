import Foundation
import Observation

/// A settings row. The two shared APIs have exactly one credential each.
public enum ProviderItem: Hashable, Sendable {
    case api(CleanupProvider), claudeCode, codex, antigravity, chatGPT(UUID?), local, fish, exa

    public var name: String {
        switch self {
        case .api(let provider):
            if provider == .openAI || provider == .anthropic { return provider.name + " API" }
            return provider.name
        case .codex: return "Codex"
        case .claudeCode: return "Claude Code"
        case .antigravity: return "Antigravity"
        case .chatGPT: return "ChatGPT"
        case .local: return "On this Mac"
        case .fish: return "Fish Audio"
        case .exa: return "Exa"
        }
    }

    public var agent: Bool { self == .codex || self == .claudeCode || self == .antigravity }

    public var cloud: AssistantSettings.Cloud? {
        switch self {
        case .api(.openAI): .openAI
        case .api(.anthropic): .anthropic
        case .codex: .codex
        case .claudeCode: .claudeCode
        case .antigravity: .antigravity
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
        case .codex: .codex
        case .claudeCode: .claudeCode
        case .antigravity: .antigravity
        case .chatGPT(let id): .chatGPT(id)
        case .local: .local
        }
    }

    var slot: String? {
        if case .chatGPT(let id) = self { return "chatGPT.\(id.uuidString)" }
        return item.cloud?.rawValue
    }
}

extension AssistantSettings {
    public func model(for connection: ProviderConnection) -> String {
        guard let slot = connection.slot else { return localModel }
        return cloudModels[slot] ?? connection.item.cloud?.suggestedModel ?? ""
    }

    public var selectedItem: ProviderItem? {
        if brain == .off { return nil }
        if brain == .local { return .local }
        return connection?.item ?? chatGPTID.map { .chatGPT($0) }
    }
}

@Observable
@MainActor
public final class ProviderSettings {
    public let assistant: AssistantSettings
    public let cleanup: CleanupSettings
    public var credentialRevision: Int { assistant.keysChanged + assistant.profileRevision }
    public private(set) var catalogs: [ProviderConnection: [ProviderModel]] = [:]
    public private(set) var issues: [ProviderItem: String] = [:]
    private var rejected: Set<String> = []
    private var requests: [ProviderItem: UUID] = [:]

    /// Ask and cleanup must share one Keychain and one preferences domain.
    public init(
        defaults: UserDefaults, keys: any KeyStore,
        http: any HTTP = URLSession.cleanup  // network-ok: Injects the assistant's existing transport, makes no request.
    ) {
        cleanup = CleanupSettings(defaults: defaults, keys: keys)
        assistant = AssistantSettings(defaults: defaults, keys: keys, http: http)
    }

    public var all: [ProviderItem] {
        var items: [ProviderItem] = [.claudeCode, .codex, .antigravity]
        if AssistantSettings.Cloud.available.contains(.chatGPT) {
            items += assistant.chatGPTIDs.map { .chatGPT($0) } + [.chatGPT(nil)]
        }
        return items + CleanupProvider.all.map(ProviderItem.api) + [.local, .fish, .exa]
    }

    public func profile(_ item: ProviderItem) -> ChatGPTAccount? {
        guard case .chatGPT(let id?) = item, AssistantSettings.Cloud.available.contains(.chatGPT) else { return nil }
        _ = assistant.profileRevision
        return ChatGPTAccounts.savedProfile(id, keys: assistant.keys)
    }

    public func connection(_ item: ProviderItem) -> ProviderConnection? {
        switch item {
        case .antigravity: return .antigravity
        case .codex: return .codex
        case .claudeCode: return .claudeCode
        case .chatGPT(let id?): return .chatGPT(id)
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
        case .fish: return FishAudioVoice.account
        case .exa: return ExaSearch.account
        default: return nil
        }
    }

    public func hasKey(_ item: ProviderItem) -> Bool {
        _ = assistant.keysChanged
        return account(item).map(assistant.keys.contains) ?? false
    }

    public func usedFor(_ item: ProviderItem) -> [String] {
        var tasks: [String] = []
        let key = account(item)
        if assistant.selectedItem == item || (key != nil && key == assistant.connection?.keyAccount) {
            tasks.append("Assistant")
        }
        if cleanup.enabled && (cleanup.provider.map(ProviderItem.api) == item || (key != nil && key == cleanup.account))
        {
            tasks.append("Cleanup")
        }
        if item == .fish && assistant.voice == .fishAudio { tasks.append("Voice") }
        return tasks
    }

    public var configured: [ProviderItem] {
        all.filter { item in
            if item == .local || item == .chatGPT(nil) { return false }
            if case .chatGPT = item { return true }
            if item.agent, let source = connection(item) {
                return catalogs[source] != nil || !assistant.model(for: source).isEmpty || issues[item] != nil
            }
            if case .api(let provider) = item, provider.editableAddress,
                !cleanup.model(for: provider).isEmpty
                    || cleanup.address(for: provider) != (provider.address?.absoluteString ?? "")
            {
                return true
            }
            return hasKey(item) || !usedFor(item).isEmpty
        }
    }

    public func problem(_ item: ProviderItem) -> String? {
        if let key = account(item), rejected.contains(key) { return "Key rejected" }
        if case .chatGPT(let id?) = item {
            switch profile(.chatGPT(id))?.status {
            case nil, .signedOut, .denied: return "Sign in again"
            case .limited: return "Plan limit reached"
            case .needsPermission: return "Enable plan access"
            case .ready: break
            }
        }
        if let issue = issues[item] { return issue }
        if case .api(let provider) = item, provider.editableAddress, cleanup.enabled,
            cleanup.provider == provider, cleanup.server == nil
        {
            return "Server unavailable"
        }
        if item == .local && assistant.brain == .local && connection(item) == nil { return "Server unavailable" }
        if item == assistant.selectedItem && assistant.selection == nil { return "Choose a model" }
        if let source = connection(item), source.requiresCatalog, let models = catalogs[source],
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
        if case .chatGPT(let id?) = item, profile(.chatGPT(id))?.status == .ready { return "Signed in" }
        if item.agent, let source = connection(item) {
            return catalogs[source] == nil ? "Uses login on this Mac" : "Signed in"
        }
        if hasKey(item) { return "Key saved" }
        if case .api(let provider) = item, !cleanup.needsKey(for: provider) { return "On this Mac" }
        return "Not connected"
    }

    public func saveKey(_ value: String?, for item: ProviderItem) throws {
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let key = account(item), trimmed != "" else { throw CleanupError.badAddress }
        try assistant.keys.setKey(trimmed, for: key)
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
            if item.agent { assistant.cloudModel = "" }
        }
        if item == .local && (error == .unreachable || error == .offline) { issues[item] = "Server unavailable" }
        if case .notSetUp(let message) = error, item.agent, let source = connection(item) {
            requests[item] = nil
            catalogs[source] = []
            let missing: [any AgentSetupError] = [
                ClaudeCodeError.missing, AntigravityError.missing, CodexError.missing,
            ]
            let login: [any AgentSetupError] = [ClaudeCodeError.signIn, AntigravityError.signIn, CodexError.signIn]
            if missing.contains(where: { $0.localizedDescription == message }) {
                issues[item] = "Not installed"
            } else if login.contains(where: { $0.localizedDescription == message }) {
                issues[item] = "Sign in again"
            } else {
                issues[item] = message
            }
            // An installed agent losing access releases Ask and the wake word.
            assistant.cloudModel = ""
        }
    }

    public func rejectKey(_ item: ProviderItem) {
        if let key = account(item) { rejected.insert(key) }
    }

    public func disconnect(_ item: ProviderItem) {
        guard item.agent, let source = connection(item), let slot = source.slot else { return }
        requests[item] = nil
        catalogs[source] = nil
        issues[item] = nil
        if assistant.selectedItem == item { assistant.brain = .off }
        assistant.cloudModels[slot] = nil
    }

    public func canUse(_ provider: CleanupProvider) -> Bool {
        let item = ProviderItem.api(provider)
        guard let key = account(item), !rejected.contains(key) else { return false }
        return !cleanup.needsKey(for: provider) || hasKey(item)
    }

    public func selectCleanup(_ provider: CleanupProvider, model: String, address: String) -> Bool {
        let id = model.trimmingCharacters(in: .whitespacesAndNewlines)
        guard address == cleanup.address(for: provider), canUse(provider), !id.isEmpty,
            provider.api != .anthropicMessages || provider.model(id) != nil
        else { return false }
        cleanup.provider = provider
        cleanup.model = id
        cleanup.enabled = true
        return true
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
        case .openAI: return canUse(.openAI)
        case .anthropic: return canUse(.anthropic)
        case .chatGPT:
            guard profile(source.item)?.status == .ready else { return false }
        case .antigravity, .claudeCode, .codex: break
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

    public func signInToAntigravity() async throws {
        try await load(.antigravity) {
            try await assistant.providers.antigravity.signIn()
            try Task.checkCancellation()
            return try await assistant.providers.models(for: .antigravity)
        }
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
        } catch {
            guard !Task.isCancelled, requests[item] == token, !(error is CancellationError) else {
                throw CancellationError()
            }
            guard connection(item) == source else { throw error }
            switch error {
            case AssistantError.badKey: rejectKey(item)
            case CodexError.missing, AntigravityError.missing, ClaudeCodeError.missing:
                catalogs[source] = []
                issues[item] = "Not installed"
            case CodexError.signIn, AntigravityError.signIn, ClaudeCodeError.signIn:
                catalogs[source] = []
                issues[item] = "Sign in again"
            case is AgentSetupError: issues[item] = error.localizedDescription
            default: issues[item] = item == .local ? "Server unavailable" : "Can’t check right now"
            }
            throw error
        }
    }
}

extension ProviderSettings {
    /// A successful check can offer a catalog before the first model is chosen. A list of models on one account still counts as one choice.
    public var quickItems: [ProviderItem] {
        guard assistant.isOn, let current = assistant.selection else { return [] }
        let ready = all.filter { item in
            if item == .local && !assistant.hasLocalChoice { return false }
            guard let source = connection(item) else { return false }
            let id = catalogs[source]?.first?.id ?? assistant.model(for: source)
            return canUse(ModelSelection(connection: source, modelID: id))
        }
        return ready.count > 1 && ready.contains(current.connection.item) ? ready : []
    }

    public func quickSwitch(_ choice: ModelSelection, revision: Int, busy: Bool) -> Bool {
        guard !busy, assistant.selectionRevision == revision,
            quickItems.contains(choice.connection.item),
            assistantOptions(choice.connection.item).contains(choice)
        else { return false }
        return select(choice)
    }
}
