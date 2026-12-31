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
        self == .claudeCLI ? operation == .polish : operation == .cleanup
    }

    public var isChatGPT: Bool {
        if case .chatGPT = self { return true }
        return false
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
        return name
    }
}

extension ProviderSettings {
    /// Cleanup runs on the downloaded model.
    public var usesDownloadedText: Bool {
        let cleansLocally = cleanup.enabled && cleanup.source == .onDevice
        return cleansLocally && LocalTextModel(rawValue: cleanup.model) == .downloaded
    }
}

@Observable
@MainActor
public final class ProviderSettings {
    public let accounts: ProviderAccounts
    public let cleanup: CleanupSettings
    public let summary: SummaryChoice
    public var credentialRevision: Int { accounts.keysChanged + accounts.profileRevision }
    public internal(set) var catalogs: [ProviderConnection: [ProviderModel]] = [:]
    /// A problem to show beside a provider: "Model unavailable", "Can’t check right now".
    var issues: [ProviderItem: String] = [:]
    public internal(set) var offersClaudeSetup = false
    let defaults: UserDefaults
    private let credentials: ProviderCredentials
    var requests: [ProviderItem: UUID] = [:]

    public init(
        defaults: UserDefaults, keys: any KeyStore,
        cleaner: (any LocalTextEngine)? = nil,
        localText: (any LocalTextEngine)? = nil,
        http: any HTTP = URLSession.cleanup  // network-ok: Reuses cleanup's HTTP client.
    ) {
        self.defaults = defaults
        credentials = ProviderCredentials(keys)
        accounts = ProviderAccounts(
            defaults: defaults, keys: credentials, http: http, cleaner: cleaner, localText: localText)
        cleanup = CleanupSettings(defaults: defaults, keys: credentials, providers: accounts.providers)
        summary = SummaryChoice(defaults: defaults)
        accounts.onAccountChange = { [weak self] in self?.accountChanged($0) }
        cleanup.onAddressChange = { [weak self] in self?.checkSummaryServer() }
        checkSummaryServer()
        checkSummaryAccount()
    }

    public var all: [ProviderItem] {
        let plans: [ProviderItem] = accounts.chatGPTIDs.map { .chatGPT($0) } + [.chatGPT(nil)]
        let cli: [ProviderItem] = accounts.claudeCodePath == nil ? [] : [.claudeCLI]
        return plans + CleanupProvider.all.map(ProviderItem.api) + cli
    }

    public func profile(_ item: ProviderItem) -> ChatGPTAccount? {
        guard case .chatGPT(let id?) = item else { return nil }
        _ = accounts.profileRevision
        return ChatGPTAccounts.savedProfile(id, keys: accounts.keys)
    }

    public func connection(_ item: ProviderItem) -> ProviderConnection? {
        switch item {
        case .chatGPT(let id?): return .chatGPT(id)
        case .claudeCLI: return accounts.claudeCodePath == nil ? nil : .claudeCLI
        case .api(let provider): return provider.catalog == nil ? nil : .api(provider)
        default: return nil
        }
    }

    func account(_ item: ProviderItem) -> String? {
        switch item {
        case .api(let provider): return cleanup.account(for: provider)
        default: return nil
        }
    }

    public func hasKey(_ item: ProviderItem) -> Bool {
        _ = accounts.keysChanged
        return account(item).map(accounts.keys.contains) ?? false
    }

    public func usedFor(_ item: ProviderItem) -> [String] {
        var tasks: [String] = []
        if cleanup.enabled && cleanup.source == item {
            tasks.append("Cleanup")
        }
        if item != .onDevice && summaryModel.item == item { tasks.append("Meeting summaries") }
        if item == .claudeCLI && !accounts.claudeModel.isEmpty { tasks.append("Polish with Claude") }
        return tasks
    }

    public func problem(_ item: ProviderItem, checkingCatalog: Bool = true) -> String? {
        _ = accounts.keysChanged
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
        if item == .claudeCLI, claudeSignInProblem != nil { return "Needs a Claude.ai sign-in" }
        if checkingCatalog, let issue = issues[item] { return issue }
        if case .api(let provider) = item, provider.editableAddress, cleanup.enabled,
            cleanup.provider == provider, cleanup.server == nil
        {
            return "Server unavailable"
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
        // The launch check may have found the Keychain locked. Once a key is saved, nothing shows there was none.
        checkSummaryAccount()
        // Before the key goes, so quitting in between can't leave a permission for the next key to revive.
        if trimmed == nil, summariesNeedKey(of: item) { summary.use(.onThisMac) }
        try accounts.keys.setKey(trimmed, for: key)
        if trimmed != nil, case .api(let server) = item, server.editableAddress, !cleanup.hasServer(server) {
            cleanup.setAddress(cleanup.address(for: server), for: server)
        }
        for affected in all where account(affected) == key {
            requests[affected] = nil
            issues[affected] = nil
            if let source = connection(affected) {
                catalogs[source] = nil
            }
        }
        if case .api = item { cleanup.credentialChanged(key) }
        accounts.keysChanged += 1
    }

    /// Adds an account, or signs `id` in again. `open` shows the sign-in page.
    public func signIn(
        returning id: UUID?, open: @escaping @MainActor @Sendable (URL) -> Bool
    ) async throws -> ChatGPTAccount {
        // As when a key is saved: after this, nothing shows it was signed out.
        checkSummaryAccount()
        return try await accounts.providers.chatGPT.signIn(
            hostID: accounts.chatGPTHostID, returning: id, open: open)
    }

    /// Returns false if the user also needs to disconnect Morse in ChatGPT settings.
    public func signOut(_ id: UUID) async throws -> Bool {
        // First, as when a key is removed.
        if summary.model.item == .chatGPT(id) { summary.use(.onThisMac) }
        return try await accounts.providers.chatGPT.signOut(id)
    }

    /// Removing `item`'s key puts meeting summaries back on this Mac.
    public func summariesNeedKey(of item: ProviderItem) -> Bool {
        guard case .api(let provider) = summary.model.item, let key = account(item) else { return false }
        return account(summary.model.item) == key && cleanup.needsKey(for: provider)
    }

    public func rejectKey(_ item: ProviderItem) {
        guard let key = account(item), !credentials.isRejected(key) else { return }
        credentials.reject(key)
        cleanup.credentialChanged(key)
        accounts.keysChanged += 1
    }

    public func canUse(_ provider: CleanupProvider) -> Bool {
        let item = ProviderItem.api(provider)
        _ = accounts.keysChanged
        guard let key = account(item), !credentials.isRejected(key) else { return false }
        return !cleanup.needsKey(for: provider) || hasKey(item)
    }

    public func hasCatalog(_ source: ProviderConnection) -> Bool { catalogs[source] != nil }

    public func models(_ source: ProviderConnection, for operation: ProviderModel.Operation) -> [ProviderModel] {
        guard source != .claudeCLI || claudeSignInProblem == nil else { return [] }
        return catalogs[source]?.filter { $0.supports(operation) } ?? []
    }

    func eligible(
        _ source: ProviderConnection, id: String, for operation: ProviderModel.Operation,
        saved: @autoclosure () -> String
    ) -> Bool {
        guard source.requiresCatalog else { return true }
        guard let models = catalogs[source] else { return saved() == id }
        return models.contains { $0.id == id && $0.supports(operation) }
    }

    public var claudeSignInMethod: String? {
        catalogs[.claudeCLI] == nil ? nil : accounts.providers.claudeCLI?.signInMethod
    }

    /// Discovery is explicit. A stale request cannot overwrite a newer catalog or a replaced credential.
    public func load(_ source: ProviderConnection) async throws {
        try await load(source) { try await accounts.providers.models(for: source) }
    }

    func load(_ source: ProviderConnection, fetch: @MainActor () async throws -> [ProviderModel]) async throws {
        let item = source.item
        let token = UUID()
        requests[item] = token
        do {
            let list = try await fetch()
            try Task.checkCancellation()
            guard requests[item] == token else { throw CancellationError() }
            catalogs[source] = list
            guard connection(item) == source else { return }
            // Only a successful catalog can confirm that a saved model was retired.
            let removed = source == .claudeCLI && !accounts.claudeModel.isEmpty && !canUseClaude(accounts.claudeModel)
            if removed {
                accounts.claudeModel = ""
                forgetClaudeChoice()
            }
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
            // The key may still write, so nothing is wrong with the provider. OpenRouter's list takes no key.
            case AssistantError.server(403) where !source.usesPublicCatalog: issues[item] = nil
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
        if profile.status == .signedOut, summary.model.item == source.item { summary.use(.onThisMac) }
    }
}
