import Foundation
import MorseCore
import MorseVoice
import Observation

/// What the user picked for the assistant in Settings: off or a cloud model, and the voice.
/// Off out of the box.
/// Preferences hold choices and opaque account IDs. Keys and ChatGPT credentials live in Keychain.
@MainActor
@Observable
public final class AssistantSettings {
    /// Which model the assistant uses. A saved choice this build doesn't know, such as the
    /// server on this Mac or the downloaded model that earlier builds offered, reads as off.
    public enum Brain: String, CaseIterable, Sendable {
        /// No assistant: Do it is off.
        case off
        /// A cloud provider, with window context only when supported.
        case cloud
    }

    /// The cloud providers with an assistant adapter.
    public enum Cloud: String, CaseIterable, Sendable {
        case openAI, anthropic, chatGPT, openRouter, claudeCLI

        package var preset: CleanupProvider? { CleanupProvider.all.first { $0.assistant == self } }
        public var name: String { self == .claudeCLI ? ProviderConnection.claudeCLI.name : preset?.name ?? "ChatGPT" }
        var apiConnection: ProviderConnection? { preset.map(ProviderConnection.api) }
        public var suggestedModel: String { preset?.models.first?.id ?? "" }

        // Older versions default unknown cloud IDs to OpenAI. Store new destinations
        // as distinct brain modes so downgrading switches them off.
        var distinctMode: Bool { self != .openAI && self != .anthropic }
    }

    /// Keep the user's Live preference while a single-request planner is selected.
    public var supportsLive: Bool { cloud != .claudeCLI }
    public var liveEnabled: Bool {
        get { supportsLive && liveRequested }
        set { liveRequested = newValue }
    }
    public private(set) var liveRequested: Bool {
        didSet {
            defaults.set(liveModel.rawValue, forKey: "assistantLiveModel")
            defaults.set(liveRequested, forKey: "assistantLiveEnabled")
            onLiveChange?()
        }
    }
    public var liveModel: LiveModel {
        didSet {
            defaults.set(liveModel.rawValue, forKey: "assistantLiveModel")
            onLiveChange?()
        }
    }
    public var liveIdle: LiveIdle {
        didSet {
            defaults.set(liveIdle.rawValue, forKey: "assistantLiveIdle")
            onLiveChange?()
        }
    }
    @ObservationIgnored public var onLiveChange: (() -> Void)?

    public var brain: Brain { didSet { saveDestination() } }
    public var cloud: Cloud { didSet { saveDestination() } }
    public var chatGPTID: UUID? { chatGPTAccount?.status == .signedOut ? nil : chatGPTAccount?.id }
    public private(set) var chatGPTAccount: ChatGPTAccount? {
        didSet { saveChoice(chatGPTID?.uuidString, for: Keys.chatGPTID) }
    }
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
    /// API key providers keep their old slots. Each ChatGPT registration gets its own.
    var cloudModels: [String: String] { didSet { saveChoice(cloudModels, for: Keys.models) } }
    /// Which voice speaks the assistant's replies, on this Mac: Kokoro.
    public var localVoice: LocalVoice { didSet { defaults.set(localVoice.rawValue, forKey: Keys.localVoice) } }
    /// Bumped when a key is saved, so views asking `hasKey` update.
    var keysChanged = 0
    /// The brain the preferences still name if it was one cut on 2026-12-16 (Codex, Claude
    /// Code or Antigravity), until anything else is picked: Settings says why the assistant is off.
    public private(set) var cutBrain: String?
    /// The user had turned that assistant off: it stays off, with the line.
    private(set) var cutBrainPaused = false
    static let cutBrains = ["codex": "Codex", "claudeCode": "Claude Code", "antigravity": "Antigravity"]

    private enum Keys {
        static let brain = "assistantBrain"
        static let cloud = "assistantCloud"
        static let models = "assistantModels"
        static let routerEfforts = "routerEfforts"
        static let efforts = "assistantThinkingEfforts"
        static let chatGPTID = "assistantChatGPTID"
        static let chatGPTIDs = "assistantChatGPTIDs"
        static let hostID = "chatGPTHostID"
        static let localVoice = "assistantLocalVoice"
    }

    private let defaults: UserDefaults
    let keys: any KeyStore
    let http: any HTTP
    private let localText: (any LocalTextEngine)?
    @ObservationIgnored var onAccountChange: ((ChatGPTAccount) -> Void)?
    @ObservationIgnored public private(set) lazy var providers = ModelProviders(
        keys: keys, http: http, localText: localText
    ) {
        [weak self] account in
        guard let self else { return }
        self.remember(account)
        self.profileRevision += 1
        self.onAccountChange?(account)
        if self.chatGPTID == account.id {
            self.chatGPTAccount = account
        } else if self.chatGPTAccount?.id == account.id {
            // Signing back in clears the failure. Only picking a model can restart listening.
            self.chatGPTAccount = nil
        }
    }

    public init(
        defaults: UserDefaults = .standard, keys: any KeyStore = Keychain(), http: any HTTP = URLSession.cleanup,
        localText: (any LocalTextEngine)? = nil
    ) {
        self.defaults = defaults
        self.keys = keys
        self.http = http
        self.localText = localText
        let savedLive = defaults.string(forKey: "assistantLiveModel").flatMap(LiveModel.init(rawValue:))
        liveModel = savedLive ?? .openAI
        liveRequested = savedLive != nil && defaults.bool(forKey: "assistantLiveEnabled")
        liveIdle = LiveIdle(rawValue: defaults.integer(forKey: "assistantLiveIdle")) ?? .minute
        let stored = defaults.string(forKey: Keys.cloud)
        let savedCloud = stored.flatMap(Cloud.init(rawValue:)) ?? .openAI
        let mode = defaults.string(forKey: Keys.brain)
        let savedBrain =
            savedCloud.distinctMode && mode == savedCloud.rawValue
            ? Brain.cloud : mode.flatMap(Brain.init(rawValue:)) ?? .off
        // A CLI account can change outside Morse. Never resume one from preferences.
        let unavailable = savedCloud == .claudeCLI || stored.map { Cloud(rawValue: $0) == nil } == true
        brain = unavailable ? .off : savedBrain
        cloud = savedCloud
        let paused = mode?.hasPrefix("paused.") == true
        let cut = mode.flatMap { AssistantSettings.cutBrains[paused ? String($0.dropFirst("paused.".count)) : $0] }
        cutBrain = cut
        cutBrainPaused = paused && cut != nil
        savedChatGPTIDs = (defaults.stringArray(forKey: Keys.chatGPTIDs) ?? []).compactMap(UUID.init(uuidString:))
        if let id = defaults.string(forKey: Keys.chatGPTID).flatMap(UUID.init(uuidString:)),
            let account = ChatGPTAccounts.savedProfile(id, keys: keys), account.status != .signedOut
        {
            chatGPTAccount = account
        }
        efforts = defaults.dictionary(forKey: Keys.efforts) as? [String: String] ?? [:]
        cloudModels = defaults.dictionary(forKey: Keys.models) as? [String: String] ?? [:]
        localVoice = defaults.string(forKey: Keys.localVoice).flatMap(LocalVoice.init(rawValue:)) ?? .kokoro
        updateSelection()
    }

    public private(set) var claudeCodePath: String?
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
        profileRevision += 1
        if cloud == .claudeCLI { brain = .off }
    }

    public func stopClaudeCode() async {
        if let client = providers.claudeCLI { closingClaude = client.stop(after: closingClaude) }
        await closingClaude?.value
    }

    private func saveDestination() {
        cutBrain = nil
        // Earlier builds interpret an unknown cloud provider as paid OpenAI, but
        // an unknown brain as off. Keep account modes distinct even while signed out.
        let account = brain == .cloud && cloud.distinctMode
        defaults.set(account ? cloud.rawValue : brain.rawValue, forKey: Keys.brain)
        saveChoice(cloud.rawValue, for: Keys.cloud)
    }

    /// The ChatGPT account the assistant uses, as the app saved it: for `morse-do`.
    nonisolated public static func savedChatGPTID(in defaults: UserDefaults) -> UUID? {
        defaults.string(forKey: Keys.chatGPTID).flatMap(UUID.init(uuidString:))
    }

    private func saveChoice(_ value: Any?, for key: String) {
        defaults.set(value, forKey: key)
        updateSelection()
    }

    public var chatGPTHostID: UUID {
        if let saved = defaults.string(forKey: Keys.hostID).flatMap(UUID.init(uuidString:)) { return saved }
        let id = UUID()
        defaults.set(id.uuidString, forKey: Keys.hostID)
        return id
    }

    private func remember(_ account: ChatGPTAccount) {
        if !savedChatGPTIDs.contains(account.id) { savedChatGPTIDs.append(account.id) }
    }

    private var modelSlot: String? {
        cloud == .chatGPT ? chatGPTID.map { "chatGPT.\($0.uuidString)" } : cloud.rawValue
    }

    /// The model for the picked cloud provider: typed, or the suggestion.
    public var cloudModel: String {
        get { modelSlot.flatMap { cloudModels[$0] } ?? cloud.suggestedModel }
        set { if let modelSlot { cloudModels[modelSlot] = newValue } }
    }

    /// A connection can list its models before the user chooses one.
    public var connection: ProviderConnection? { connection(for: brain) }

    /// A paused destination remains off in older builds. Keep all model and account
    /// details in their original slots. Resuming still requires ProviderSettings.select.
    public func pause() {
        guard brain != .off else { return }
        let mode = brain == .cloud ? cloud.rawValue : brain.rawValue
        brain = .off
        defaults.set("paused." + mode, forKey: Keys.brain)
    }

    public var pausedSelection: ModelSelection? {
        // Claude Code always needs the sign-in and destination review, even after a pause.
        guard brain == .off, cloud != .claudeCLI,
            let mode = defaults.string(forKey: Keys.brain), mode.hasPrefix("paused.")
        else {
            return nil
        }
        let name = String(mode.dropFirst("paused.".count))
        let prior = name == cloud.rawValue ? Brain.cloud : Brain(rawValue: name)
        guard let prior, let source = connection(for: prior) else { return nil }
        let choice = modelSelection(source, id: model(for: source))
        return choice.modelID.isEmpty ? nil : choice
    }

    private func connection(for brain: Brain) -> ProviderConnection? {
        switch brain {
        case .off: return nil
        case .cloud:
            if cloud == .chatGPT {
                guard let chatGPTAccount, chatGPTAccount.status == .ready else { return nil }
                return .chatGPT(chatGPTAccount.id)
            }
            if cloud == .claudeCLI { return providers.claudeCLI == nil ? nil : .claudeCLI }
            return cloud.apiConnection
        }
    }

    private var efforts: [String: String] {
        didSet { defaults.set(efforts, forKey: Keys.efforts) }
    }

    public func effort(for choice: ModelSelection) -> ThinkingEffort? {
        guard let value = efforts[choice.effortKey].flatMap(ThinkingEffort.init(rawValue:)),
            choice.supportedEfforts.contains(value)
        else { return nil }
        return value
    }

    public func setEffort(_ value: ThinkingEffort?, for choice: ModelSelection) {
        guard value.map(choice.supportedEfforts.contains) ?? true else { return }
        efforts[choice.effortKey] = value?.rawValue
    }

    public private(set) var selection: ModelSelection?
    public private(set) var isOn = false
    /// Bumped on every change of model or credential.
    public private(set) var selectionRevision = 0
    @ObservationIgnored public var onSelectionChange: ((_ activationChanged: Bool) -> Void)?

    var profileRevision = 0
    @ObservationIgnored private var applying = false

    /// Publish the provider, account and model together.
    func apply(_ choice: ModelSelection, profile: ChatGPTAccount?) {
        guard let destination = choice.connection.item.cloud else { return }
        applying = true
        rememberEfforts(choice)
        if let profile { chatGPTAccount = profile }
        cloud = destination
        cloudModel = choice.modelID
        brain = .cloud
        applying = false
        updateSelection()
    }

    func credentialChanged(_ account: String) {
        keysChanged += 1
        if liveEnabled, liveModel.provider.keyAccount == account { onLiveChange?() }
        if selection?.connection.keyAccount == account {
            selectionRevision += 1
            onSelectionChange?(false)
        }
    }

    // Only remember advertised controls for the saved model. Runtime checks the
    // current catalog again before including an override or sending a picture.
    func modelSelection(_ source: ProviderConnection, id: String) -> ModelSelection {
        var choice = ModelSelection(connection: source, modelID: id)
        if source.usesPublicCatalog,
            let saved = defaults.dictionary(forKey: Keys.routerEfforts)?[id] as? [String]
        {
            choice.catalogEfforts = saved.compactMap(ThinkingEffort.init(rawValue:))
        }
        return choice
    }

    func rememberEfforts(_ choice: ModelSelection) {
        guard choice.connection.usesPublicCatalog else { return }
        defaults.set([choice.modelID: choice.catalogEfforts.map(\.rawValue)], forKey: Keys.routerEfforts)
        // A refreshed menu changes only what the next request can ask for.
        if !applying, selection?.connection == choice.connection, selection?.modelID == choice.modelID {
            selection = choice
        }
    }

    private func updateSelection() {
        guard !applying else { return }
        let choice = connection.flatMap { connection -> ModelSelection? in
            let model = modelSelection(connection, id: model(for: connection))
            if connection.requiresCatalog, model.modelID.isEmpty { return nil }
            return model
        }
        // Catalog-only providers need an explicit model before enabling Assistant.
        let enabled = brain == .cloud && (!cloud.distinctMode || choice != nil)
        let activationChanged = enabled != isOn
        guard activationChanged || selection != choice else { return }
        selection = choice
        isOn = enabled
        selectionRevision += 1
        onSelectionChange?(activationChanged)
    }
}
