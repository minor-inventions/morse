import Foundation
import MorseModelCore
import Observation

/// The accounts and keys every feature shares: ChatGPT sign-ins, API keys and Claude Code.
/// Which provider a feature uses is that feature's own choice.
/// Preferences hold opaque account IDs. Keys and ChatGPT credentials live in Keychain.
@MainActor
@Observable
public final class ProviderAccounts {
    /// The ChatGPT accounts whose sign-in is still in the Keychain. An account whose item is gone
    /// (deleted, a reset keychain, preferences copied without it) can't sign in again: its ID
    /// stays saved, unlisted.
    public var chatGPTIDs: [UUID] {
        _ = profileRevision
        return savedChatGPTIDs.filter { keys.contains(ChatGPTAccounts.account($0)) }
    }
    private var savedChatGPTIDs: [UUID] {
        didSet { defaults.set(savedChatGPTIDs.map(\.uuidString), forKey: Keys.chatGPTIDs) }
    }
    /// Bumped when a key is saved, so views asking `hasKey` update.
    var keysChanged = 0
    var profileRevision = 0

    // Shipped names. Changing one would sign people out.
    private enum Keys {
        static let chatGPTIDs = "assistantChatGPTIDs"
        static let hostID = "chatGPTHostID"
    }

    private let defaults: UserDefaults
    let keys: any KeyStore
    let http: any HTTP
    private let cleaner: (any LocalTextEngine)?
    private let localText: (any LocalTextEngine)?
    @ObservationIgnored var onAccountChange: ((ChatGPTAccount) -> Void)?
    @ObservationIgnored public private(set) lazy var providers = ModelProviders(
        keys: keys, http: http, cleaner: cleaner, localText: localText
    ) {
        [weak self] account in
        guard let self else { return }
        if !self.savedChatGPTIDs.contains(account.id) { self.savedChatGPTIDs.append(account.id) }
        self.profileRevision += 1
        self.onAccountChange?(account)
    }

    #if DEBUG
        func showForSnapshot(_ ids: [UUID]) {
            savedChatGPTIDs = ids
            profileRevision += 1
        }
    #endif

    public init(
        defaults: UserDefaults = .standard, keys: any KeyStore = Keychain(), http: any HTTP = URLSession.cleanup,
        cleaner: (any LocalTextEngine)? = nil,
        localText: (any LocalTextEngine)? = nil
    ) {
        self.defaults = defaults
        self.keys = keys
        self.http = http
        self.cleaner = cleaner
        self.localText = localText
        savedChatGPTIDs = (defaults.stringArray(forKey: Keys.chatGPTIDs) ?? []).compactMap(UUID.init(uuidString:))
    }

    public var chatGPTHostID: UUID {
        if let saved = defaults.string(forKey: Keys.hostID).flatMap(UUID.init(uuidString:)) { return saved }
        let id = UUID()
        defaults.set(id.uuidString, forKey: Keys.hostID)
        return id
    }

    /// The Claude Code model picked for polishing a past dictation. Empty until the user picks one.
    public internal(set) var claudeModel = "" { didSet { if claudeModel != oldValue { claudeRevision += 1 } } }
    /// Bumped when that model or its connection changes, so an open sheet can't send to another.
    public private(set) var claudeRevision = 0
    public private(set) var claudeCodePath: String?
    @ObservationIgnored var installationTask: Task<Void, Error>?
    @ObservationIgnored private var closingClaude: Task<Void, Never>?

    func offerInstalledClaudeCode(home: URL, systemRoot: URL, environment: [String: String]) {
        guard providers.claudeCLI == nil else { return }
        providers.claudeCLI = .installed(home: home, systemRoot: systemRoot, environment: environment)
        claudeCodePath = providers.claudeCLI?.installationURL.path
    }

    func withdrawClaudeCode() {
        guard let client = providers.claudeCLI else { return }
        closingClaude = client.stop(after: closingClaude)
        providers.claudeCLI = nil
        claudeCodePath = nil
        claudeModel = ""
        profileRevision += 1
        claudeRevision += 1
    }

    public func stopClaudeCode() async {
        let installer = installationTask
        installer?.cancel()
        withdrawClaudeCode()
        _ = await installer?.result
        await closingClaude?.value
    }
}
