import Foundation
import MorseCore
import Observation

/// What the user picked for the assistant in Settings: off, a cloud model, or a server on
/// this Mac, and whether it may see a picture of the window. Off
/// out of the box.
/// Preferences hold choices and opaque account IDs. Keys and ChatGPT credentials live in Keychain.
@MainActor
@Observable
public final class AssistantSettings {
    /// Where the answers come from.
    public enum Brain: String, CaseIterable, Sendable {
        /// No assistant: ⌥⇧Space isn't taken, and "ask" after the wake word is dictation.
        case off
        /// A cloud provider, with window context only when supported.
        case cloud
        /// A server on this Mac that speaks OpenAI's API: nothing leaves the Mac.
        case local
        /// Downloaded text model. No server or implicit connection.
        case onDevice
    }

    public enum Voice: String, Sendable {
        case mac, fishAudio
    }

    /// The cloud providers with an assistant adapter.
    public enum Cloud: String, CaseIterable, Sendable {
        case openAI, anthropic, chatGPT, antigravity, claudeCode, codex

        /// Locally built apps can use the browser flow in Debug and Release.
        /// The private distribution feed stays gated until it has plan approval.
        public static var available: [Cloud] {
            available(updateFeed: Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") as? String)
        }

        static func available(updateFeed: String?) -> [Cloud] {
            let other: [Cloud] = [.antigravity, .claudeCode, .codex, .openAI, .anthropic]
            return updateFeed?.isEmpty == false ? other : [.chatGPT] + other
        }

        public var name: String {
            switch self {
            case .chatGPT: "ChatGPT"
            case .antigravity: ProviderConnection.antigravity.name
            case .codex: ProviderConnection.codex.name
            case .claudeCode: ProviderConnection.claudeCode.name
            case .openAI: CleanupProvider.openAI.name
            case .anthropic: CleanupProvider.anthropic.name
            }
        }

        var apiConnection: ProviderConnection? {
            switch self {
            case .openAI: .openAI
            case .anthropic: .anthropic
            case .chatGPT, .antigravity, .claudeCode, .codex: nil
            }
        }

        /// API providers suggest a fast model that reads pictures (docs/research/assistant.md §4).
        public var suggestedModel: String {
            switch self {
            case .chatGPT, .antigravity, .claudeCode, .codex: ""
            case .openAI: CleanupModel.gptLuna.id
            case .anthropic: CleanupModel.claudeHaiku.id
            }
        }
    }

    /// The local server's usual address and model: `mlx_vlm.server` serving the model the
    /// research measured (Qwen3-VL-4B, 4-bit: 2.5 s to the first word with a screenshot on
    /// an M4 Pro). LM Studio (port 1234) and Ollama (11434) work by changing them.
    public static let localAddress = "http://127.0.0.1:8080/v1"
    public static let localModel = "mlx-community/Qwen3-VL-4B-Instruct-4bit"

    public var brain: Brain { didSet { saveDestination() } }
    public var cloud: Cloud { didSet { saveDestination() } }
    public var chatGPTID: UUID? { chatGPTAccount?.status == .signedOut ? nil : chatGPTAccount?.id }
    public private(set) var chatGPTAccount: ChatGPTAccount? {
        didSet { saveChoice(chatGPTID?.uuidString, for: Keys.chatGPTID) }
    }
    public private(set) var chatGPTIDs: [UUID] {
        didSet { defaults.set(chatGPTIDs.map(\.uuidString), forKey: Keys.chatGPTIDs) }
    }
    /// API key providers keep their old slots. Each ChatGPT registration gets its own.
    var cloudModels: [String: String] { didSet { saveChoice(cloudModels, for: Keys.models) } }
    public var localAddress: String {
        // Keep invalid edits in the field, never in preferences. An empty address also
        // prevents a restart from silently switching back to the default server.
        didSet { saveChoice(localServer?.absoluteString ?? "", for: Keys.address) }
    }
    public var localModel: String { didSet { saveChoice(localModel, for: Keys.localModel) } }
    /// "Let the assistant see a picture of the window": off by default, and Screen
    /// Recording is asked for only when it's turned on.
    public var seesPictures: Bool { didSet { defaults.set(seesPictures, forKey: Keys.pictures) } }
    /// Who speaks the answers: this Mac (Kokoro) by default, or a cloud voice with the
    /// user's key.
    public var voice: Voice { didSet { defaults.set(voice.rawValue, forKey: Keys.voice) } }
    /// Which voice speaks on this Mac: Kokoro by default, or Phonon. Also the
    /// voice behind a cloud one when it fails.
    public var localVoice: LocalVoice { didSet { defaults.set(localVoice.rawValue, forKey: Keys.localVoice) } }
    /// The Fish Audio voice's ID; blank is `FishAudioVoice.defaultVoice`.
    public var fishVoice: String { didSet { defaults.set(fishVoice, forKey: Keys.fishVoice) } }
    /// Bumped when a key is saved, so views asking `hasKey` update.
    var keysChanged = 0

    private enum Keys {
        static let brain = "assistantBrain"
        static let cloud = "assistantCloud"
        static let models = "assistantModels"
        static let chatGPTID = "assistantChatGPTID"
        static let chatGPTIDs = "assistantChatGPTIDs"
        static let hostID = "chatGPTHostID"
        static let address = "assistantLocalAddress"
        static let localModel = "assistantLocalModel"
        static let pictures = "assistantPictures"
        static let voice = "assistantVoice"
        static let fishVoice = "assistantFishVoice"
        static let localVoice = "assistantLocalVoice"
    }

    private let defaults: UserDefaults
    let keys: any KeyStore
    private let http: any HTTP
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
        let savedCloud = defaults.string(forKey: Keys.cloud).flatMap(Cloud.init(rawValue:)) ?? .openAI
        let mode = defaults.string(forKey: Keys.brain)
        let savedBrain =
            savedCloud.apiConnection == nil && mode == savedCloud.rawValue
            ? Brain.cloud : mode.flatMap(Brain.init(rawValue:)) ?? .off
        let available = Cloud.available.contains(savedCloud)
        brain = !available && savedBrain == .cloud ? .off : savedBrain
        cloud = available ? savedCloud : .openAI
        chatGPTIDs = (defaults.stringArray(forKey: Keys.chatGPTIDs) ?? []).compactMap(UUID.init(uuidString:))
        if Cloud.available.contains(.chatGPT),
            let id = defaults.string(forKey: Keys.chatGPTID).flatMap(UUID.init(uuidString:)),
            let account = ChatGPTAccounts.savedProfile(id, keys: keys), account.status != .signedOut
        {
            chatGPTAccount = account
        }
        cloudModels = defaults.dictionary(forKey: Keys.models) as? [String: String] ?? [:]
        localAddress = defaults.string(forKey: Keys.address) ?? Self.localAddress
        localModel = defaults.string(forKey: Keys.localModel) ?? Self.localModel
        seesPictures = defaults.bool(forKey: Keys.pictures)
        voice = defaults.string(forKey: Keys.voice).flatMap(Voice.init(rawValue:)) ?? .mac
        fishVoice = defaults.string(forKey: Keys.fishVoice) ?? ""
        localVoice = defaults.string(forKey: Keys.localVoice).flatMap(LocalVoice.init(rawValue:)) ?? .kokoro
        updateSelection()
    }

    private func saveDestination() {
        // Earlier builds interpret an unknown cloud provider as paid OpenAI, but
        // an unknown brain as off. Keep account modes distinct even while signed out.
        let account = brain == .cloud && cloud.apiConnection == nil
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

    /// Only the original API adapters implement action tools. ActionGate still has the final say.
    public var allowsActionTools: Bool { brain == .cloud && cloud.apiConnection != nil }

    /// Antigravity and Claude Code get only finished questions and spoken follow-ups.
    public var spokenQuestionsOnly: Bool {
        brain == .onDevice || (brain == .cloud && (cloud == .antigravity || cloud == .claudeCode))
    }

    public var chatGPTHostID: UUID {
        if let saved = defaults.string(forKey: Keys.hostID).flatMap(UUID.init(uuidString:)) { return saved }
        let id = UUID()
        defaults.set(id.uuidString, forKey: Keys.hostID)
        return id
    }

    private func remember(_ account: ChatGPTAccount) {
        if !chatGPTIDs.contains(account.id) { chatGPTIDs.append(account.id) }
    }

    /// A credential failure can stop the current answer before the stream reports
    /// its error. Keep the reason available to the speaker even with Settings closed.
    public var accountIssue: ChatGPTError? {
        guard brain == .cloud, cloud == .chatGPT else { return nil }
        return switch chatGPTAccount?.status {
        case .signedOut: .signIn
        case .limited: .usageLimit
        case .needsPermission, .denied: .permission
        case .ready, nil: nil
        }
    }

    private var modelSlot: String? {
        cloud == .chatGPT ? chatGPTID.map { "chatGPT.\($0.uuidString)" } : cloud.rawValue
    }

    /// The model for the picked cloud provider: typed, or the suggestion.
    public var cloudModel: String {
        get { modelSlot.flatMap { cloudModels[$0] } ?? cloud.suggestedModel }
        set { if let modelSlot { cloudModels[modelSlot] = newValue } }
    }

    /// The cloud voice picked, with its key read from the Keychain, or nil to speak on this
    /// Mac: when none is picked, or its key is missing.
    public func makeCloudVoice(base: URL = FishAudioVoice.address, http: any HTTP = URLSession.cleanup)
        -> (any TextToSpeech)?
    {
        switch voice {
        case .mac: return nil
        case .fishAudio:
            guard let key = keys.key(for: FishAudioVoice.account) else { return nil }
            return FishAudioVoice(key: key, voiceID: fishVoice, base: base, http: http)
        }
    }

    /// Web search through Exa with the saved key, or nil without one: then a search opens the
    /// browser instead.
    public func makeWebSearch(http: any HTTP = URLSession.cleanup) -> ExaSearch? {
        keys.key(for: ExaSearch.account).map { ExaSearch(key: $0, http: http) }
    }

    /// The voices in the user's own Fish Audio account, read with their key. Empty without one.
    public func myFishVoices() async throws -> [FishAudioVoices.Voice] {
        guard let key = keys.key(for: FishAudioVoice.account) else { return [] }
        return try await FishAudioVoices.mine(key: key)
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
        guard brain == .off, let mode = defaults.string(forKey: Keys.brain), mode.hasPrefix("paused.") else {
            return nil
        }
        let name = String(mode.dropFirst("paused.".count))
        let prior = name == cloud.rawValue ? Brain.cloud : Brain(rawValue: name)
        guard let prior, let source = connection(for: prior) else { return nil }
        let choice = ModelSelection(connection: source, modelID: model(for: source))
        return choice.modelID.isEmpty ? nil : choice
    }

    private func connection(for brain: Brain) -> ProviderConnection? {
        switch brain {
        case .off: return nil
        case .cloud:
            guard Cloud.available.contains(cloud) else { return nil }
            if cloud == .antigravity { return .antigravity }
            if cloud == .codex { return .codex }
            if cloud == .claudeCode { return .claudeCode }
            if cloud == .chatGPT {
                guard let chatGPTAccount, chatGPTAccount.status == .ready else { return nil }
                return .chatGPT(chatGPTAccount.id)
            }
            return cloud.apiConnection
        case .onDevice: return localText?.isInstalled == true ? .onDevice : nil
        case .local: return localServer.map(ProviderConnection.local)
        }
    }

    /// A suggested localhost URL is not evidence that the user has configured a server.
    var hasLocalChoice: Bool {
        brain == .local || defaults.string(forKey: Keys.localModel) != nil
    }

    private var localServer: URL? { ProviderConnection.localURL(localAddress) }

    public private(set) var selection: ModelSelection?
    public private(set) var isOn = false
    /// Capture this at release. Even changing away and back ends the old question.
    public private(set) var selectionRevision = 0
    @ObservationIgnored public var onSelectionChange: ((_ activationChanged: Bool) -> Void)?

    var profileRevision = 0
    @ObservationIgnored private var applying = false

    /// Publish the destination, account and model together, even when leaving local mode.
    func apply(_ choice: ModelSelection, cloud provider: Cloud?, profile: ChatGPTAccount?) {
        applying = true
        if let provider {
            if let profile { chatGPTAccount = profile }
            cloud = provider
            cloudModel = choice.modelID
            brain = .cloud
        } else if choice.connection == .onDevice {
            brain = .onDevice
        } else if case .local(let url) = choice.connection {
            localAddress = url.absoluteString
            localModel = choice.modelID
            brain = .local
        }
        applying = false
        updateSelection()
    }

    func credentialChanged(_ account: String) {
        keysChanged += 1
        if selection?.connection.keyAccount == account {
            selectionRevision += 1
            onSelectionChange?(false)
        }
    }

    private func updateSelection() {
        guard !applying else { return }
        let choice = connection.flatMap { connection -> ModelSelection? in
            let model = ModelSelection(connection: connection, modelID: model(for: connection))
            if connection.requiresCatalog, model.modelID.isEmpty { return nil }
            return model
        }
        let enabled =
            brain == .onDevice || (brain == .cloud && cloud.apiConnection == nil) ? choice != nil : brain != .off
        let activationChanged = enabled != isOn
        guard activationChanged || selection != choice else { return }
        selection = choice
        isOn = enabled
        selectionRevision += 1
        onSelectionChange?(activationChanged)
    }

    /// Who the question goes to, for Settings and the voice's errors.
    public var destination: String {
        switch brain {
        case .off: "nobody"
        case .cloud: cloud.name
        case .local: "the server on this Mac"
        case .onDevice: "this Mac"
        }
    }

    /// Where the next question goes, for `Warmup`: the cloud provider's address, nil for
    /// a server on this Mac (nothing to warm) or none picked. Reads no key.
    public var warmupURL: URL? {
        guard brain == .cloud else { return nil }
        switch cloud {
        case .anthropic: return AnthropicCleanup.endpoint
        case .openAI: return OpenAICompatibleCleanup.openAI
        case .chatGPT, .antigravity, .claudeCode, .codex: return nil
        }
    }

    /// The assistant for the current choices, reading the key from the Keychain. Throws
    /// `AssistantError.notSetUp` saying what's missing.
    public func makeAssistant() throws -> any Assistant {
        guard let selection else {
            if brain == .local { throw AssistantError.notSetUp("The assistant's server must be on this Mac.") }
            throw AssistantError.notSetUp("Pick a model for the assistant in Settings.")
        }
        return try providers.assistant(for: selection)
    }
}
