import Foundation
import MorseCore
import Observation

/// What the user picked for the assistant in Settings: off, a cloud model, or a server on
/// this Mac, and whether it may see a picture of the window
/// (docs/adr/0026-the-assistant-s-model-is-a-provider-the-user-pic.md,
/// docs/adr/0025-morse-looks-at-the-screen-only-when-asked-access.md). Off out of the box.
/// Preferences hold model choices. API keys stay in Keychain.
@MainActor
@Observable
public final class AssistantSettings {
    /// Where the answers come from.
    public enum Brain: String, CaseIterable, Sendable {
        /// No assistant: ⌥⇧Space isn't taken, and "ask" after the wake word is dictation.
        case off
        /// A cloud provider: the question and what Morse saw go to it.
        case cloud
        /// A server on this Mac that speaks OpenAI's API: nothing leaves the Mac.
        case local
    }

    /// The cloud providers with an assistant adapter.
    public enum Cloud: String, CaseIterable, Sendable {
        case openAI, anthropic

        public var name: String {
            switch self {
            case .openAI: CleanupProvider.openAI.name
            case .anthropic: CleanupProvider.anthropic.name
            }
        }

        var apiConnection: ProviderConnection {
            switch self {
            case .openAI: .openAI
            case .anthropic: .anthropic
            }
        }

        /// What the model field starts with: each provider's fastest model that reads
        /// pictures, with reasoning off (docs/research/assistant.md §4). Editable.
        public var suggestedModel: String {
            switch self {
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

    public var brain: Brain { didSet { saveChoice(brain.rawValue, for: Keys.brain) } }
    public var cloud: Cloud { didSet { saveChoice(cloud.rawValue, for: Keys.cloud) } }
    /// The model typed for each cloud provider, by `Cloud` raw value.
    private var cloudModels: [String: String] { didSet { saveChoice(cloudModels, for: Keys.models) } }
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
    /// user's key (docs/adr/0033-cloud-voices-the-user-opts-into-with-their-own-k.md).
    public var voice: Voice { didSet { defaults.set(voice.rawValue, forKey: Keys.voice) } }
    /// Which voice speaks on this Mac: Kokoro by default, or Phonon (ADR 0034). Also the
    /// voice behind a cloud one when it fails.
    public var localVoice: LocalVoice { didSet { defaults.set(localVoice.rawValue, forKey: Keys.localVoice) } }
    /// The Fish Audio voice's ID; blank is `FishAudioVoice.defaultVoice`.
    public var fishVoice: String { didSet { defaults.set(fishVoice, forKey: Keys.fishVoice) } }
    /// Bumped when a key is saved, so views asking `hasKey` update.
    private var keysChanged = 0

    private enum Keys {
        static let brain = "assistantBrain"
        static let cloud = "assistantCloud"
        static let models = "assistantModels"
        static let address = "assistantLocalAddress"
        static let localModel = "assistantLocalModel"
        static let pictures = "assistantPictures"
        static let voice = "assistantVoice"
        static let fishVoice = "assistantFishVoice"
        static let localVoice = "assistantLocalVoice"
    }

    private let defaults: UserDefaults
    private let keys: any KeyStore
    public let providers: ModelProviders

    public init(
        defaults: UserDefaults = .standard, keys: any KeyStore = Keychain(), http: any HTTP = URLSession.cleanup
    ) {
        self.defaults = defaults
        self.keys = keys
        providers = ModelProviders(keys: keys, http: http)
        brain = defaults.string(forKey: Keys.brain).flatMap(Brain.init(rawValue:)) ?? .off
        cloud = defaults.string(forKey: Keys.cloud).flatMap(Cloud.init(rawValue:)) ?? .openAI
        cloudModels = defaults.dictionary(forKey: Keys.models) as? [String: String] ?? [:]
        localAddress = defaults.string(forKey: Keys.address) ?? Self.localAddress
        localModel = defaults.string(forKey: Keys.localModel) ?? Self.localModel
        seesPictures = defaults.bool(forKey: Keys.pictures)
        voice = defaults.string(forKey: Keys.voice).flatMap(Voice.init(rawValue:)) ?? .mac
        fishVoice = defaults.string(forKey: Keys.fishVoice) ?? ""
        localVoice = defaults.string(forKey: Keys.localVoice).flatMap(LocalVoice.init(rawValue:)) ?? .kokoro
        updateSelection()
    }

    private func saveChoice(_ value: Any?, for key: String) {
        defaults.set(value, forKey: key)
        updateSelection()
    }

    /// The model for the picked cloud provider: typed, or the suggestion.
    public var cloudModel: String {
        get { cloudModels[cloud.rawValue] ?? cloud.suggestedModel }
        set { cloudModels[cloud.rawValue] = newValue }
    }

    /// Whether a key is saved for the picked cloud provider. Doesn't read it.
    public var hasKey: Bool {
        _ = keysChanged
        return cloud.apiConnection.keyAccount.map(keys.contains) ?? false
    }

    /// Saves a key for the picked cloud provider, in the item cleanup uses too. Blank does nothing.
    public func setKey(_ key: String, for provider: Cloud? = nil) throws {
        let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let account = (provider ?? cloud).apiConnection.keyAccount, !key.isEmpty else { return }
        try keys.setKey(key, for: account)
        keysChanged += 1
    }

    /// The voices to pick from. Each cloud one needs the user's own key; the next ones
    /// (ElevenLabs, OpenAI, Cartesia) go here as cases, each with an adapter and an ADR row.
    public enum Voice: String, CaseIterable, Sendable {
        /// The voice on this Mac the user picked (`localVoice`), Apple's while it downloads. Nothing leaves.
        case mac
        /// Fish Audio: each sentence's text goes to Fish Audio to be spoken.
        case fishAudio

        public var name: String {
            switch self {
            case .mac: "On this Mac"
            case .fishAudio: "Fish Audio"
            }
        }

        /// The Keychain item for its key, beside the cleanup and assistant keys.
        var account: String? {
            switch self {
            case .mac: nil
            case .fishAudio: "fish-audio"
            }
        }
    }

    /// Whether a key is saved for the picked cloud voice. Doesn't read it.
    public var hasVoiceKey: Bool {
        _ = keysChanged
        return voice.account.map(keys.contains) ?? false
    }

    /// Saves a key for the picked cloud voice. Blank does nothing.
    public func setVoiceKey(_ key: String) throws {
        let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let account = voice.account, !key.isEmpty else { return }
        try keys.setKey(key, for: account)
        keysChanged += 1
    }

    public func removeVoiceKey() throws {
        guard let account = voice.account else { return }
        try keys.setKey(nil, for: account)
        keysChanged += 1
    }

    /// The cloud voice picked, with its key read from the Keychain, or nil to speak on this
    /// Mac: when none is picked, or its key is missing.
    public func makeCloudVoice(base: URL = FishAudioVoice.address, http: any HTTP = URLSession.cleanup)
        -> (any TextToSpeech)?
    {
        switch voice {
        case .mac: return nil
        case .fishAudio:
            guard let key = voice.account.flatMap(keys.key) else { return nil }
            return FishAudioVoice(key: key, voiceID: fishVoice, base: base, http: http)
        }
    }

    /// Whether an Exa key is saved for web search (ADR 0043). Doesn't read it.
    public var hasSearchKey: Bool {
        _ = keysChanged
        return keys.contains(ExaSearch.account)
    }

    /// Saves the Exa key. Blank does nothing.
    public func setSearchKey(_ key: String) throws {
        let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return }
        try keys.setKey(key, for: ExaSearch.account)
        keysChanged += 1
    }

    public func removeSearchKey() throws {
        try keys.setKey(nil, for: ExaSearch.account)
        keysChanged += 1
    }

    /// Web search through Exa with the saved key, or nil without one: then a search opens the
    /// browser instead (ADR 0043).
    public func makeWebSearch(http: any HTTP = URLSession.cleanup) -> ExaSearch? {
        keys.key(for: ExaSearch.account).map { ExaSearch(key: $0, http: http) }
    }

    /// The voices in the user's own Fish Audio account, read with their key. Empty without one.
    public func myFishVoices() async throws -> [FishAudioVoices.Voice] {
        guard let key = Voice.fishAudio.account.flatMap(keys.key) else { return [] }
        return try await FishAudioVoices.mine(key: key)
    }

    /// A connection can list its models before the user chooses one.
    public var connection: ProviderConnection? {
        switch brain {
        case .off: return nil
        case .cloud:
            return cloud.apiConnection
        case .local: return localServer.map(ProviderConnection.local)
        }
    }

    private var localServer: URL? {
        guard let url = URL(string: localAddress.trimmingCharacters(in: .whitespacesAndNewlines)),
            ProviderConnection.isLocalServer(url)
        else { return nil }
        return url
    }

    public private(set) var selection: ModelSelection?
    public private(set) var isOn = false
    /// Capture this at release. Even changing away and back ends the old question.
    public private(set) var selectionRevision = 0
    @ObservationIgnored public var onSelectionChange: ((_ activationChanged: Bool) -> Void)?

    private func updateSelection() {
        let choice = connection.map {
            ModelSelection(connection: $0, modelID: brain == .local ? localModel : cloudModel)
        }
        let enabled = brain != .off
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
        }
    }

    /// Where the next question goes, for `Warmup`: the cloud provider's address, nil for
    /// a server on this Mac (nothing to warm) or none picked. Reads no key.
    public var warmupURL: URL? {
        guard brain == .cloud else { return nil }
        switch cloud {
        case .anthropic: return AnthropicCleanup.endpoint
        case .openAI: return OpenAICompatibleCleanup.openAI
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
