import Foundation
import MorseCore
import Observation

/// What the user picked for the assistant in Settings: off, a cloud model, or a server on
/// this Mac, and whether it may see a picture of the window
/// (docs/adr/0026-the-assistant-s-model-is-a-provider-the-user-pic.md,
/// docs/adr/0025-morse-looks-at-the-screen-only-when-asked-access.md). Off out of the box.
/// Choices go in preferences; keys stay in the Keychain items cleanup uses, read only
/// when a question is asked.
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

        var provider: CleanupProvider { self == .openAI ? .openAI : .anthropic }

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

    public var brain: Brain { didSet { defaults.set(brain.rawValue, forKey: Keys.brain) } }
    public var cloud: Cloud { didSet { defaults.set(cloud.rawValue, forKey: Keys.cloud) } }
    /// The model typed for each cloud provider, by `Cloud` raw value.
    private var cloudModels: [String: String] { didSet { defaults.set(cloudModels, forKey: Keys.models) } }
    public var localAddress: String { didSet { defaults.set(localAddress, forKey: Keys.address) } }
    public var localModel: String { didSet { defaults.set(localModel, forKey: Keys.localModel) } }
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

    public init(defaults: UserDefaults = .standard, keys: any KeyStore = Keychain()) {
        self.defaults = defaults
        self.keys = keys
        brain = defaults.string(forKey: Keys.brain).flatMap(Brain.init(rawValue:)) ?? .off
        cloud = defaults.string(forKey: Keys.cloud).flatMap(Cloud.init(rawValue:)) ?? .openAI
        cloudModels = defaults.dictionary(forKey: Keys.models) as? [String: String] ?? [:]
        localAddress = defaults.string(forKey: Keys.address) ?? Self.localAddress
        localModel = defaults.string(forKey: Keys.localModel) ?? Self.localModel
        seesPictures = defaults.bool(forKey: Keys.pictures)
        voice = defaults.string(forKey: Keys.voice).flatMap(Voice.init(rawValue:)) ?? .mac
        fishVoice = defaults.string(forKey: Keys.fishVoice) ?? ""
        localVoice = defaults.string(forKey: Keys.localVoice).flatMap(LocalVoice.init(rawValue:)) ?? .kokoro
    }

    public var isOn: Bool { brain != .off }

    /// The model for the picked cloud provider: typed, or the suggestion.
    public var cloudModel: String {
        get { cloudModels[cloud.rawValue] ?? cloud.suggestedModel }
        set { cloudModels[cloud.rawValue] = newValue }
    }

    /// The Keychain item for the picked cloud provider: the one cleanup saves its key in.
    private var account: String? {
        CleanupSettings.account(for: cloud.provider.api, server: cloud.provider.address)
    }

    /// Whether a key is saved for the picked cloud provider. Doesn't read it.
    public var hasKey: Bool {
        _ = keysChanged
        return account.map(keys.contains) ?? false
    }

    /// Saves a key for the picked cloud provider, in the item cleanup uses too. Blank does nothing.
    public func setKey(_ key: String) throws {
        let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let account, !key.isEmpty else { return }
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

    /// The local server, if the address is usable: plain http or https, on this Mac only.
    var localServer: URL? {
        let url = URL(string: localAddress.trimmingCharacters(in: .whitespaces))
        guard let url, ["http", "https"].contains(url.scheme?.lowercased() ?? ""), CleanupSettings.isThisMac(url) else {
            return nil
        }
        return url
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
        switch brain {
        case .off:
            throw AssistantError.notSetUp("Pick a model for the assistant in Settings.")
        case .local:
            guard let server = localServer else {
                throw AssistantError.notSetUp("The assistant's server must be on this Mac.")
            }
            let model = localModel.trimmingCharacters(in: .whitespaces)
            guard !model.isEmpty else { throw AssistantError(CleanupError.noModel) }
            return OpenAICompatibleAssistant(baseURL: server, model: model, key: nil, provider: destination)
        case .cloud:
            let model = cloudModel.trimmingCharacters(in: .whitespaces)
            guard !model.isEmpty else { throw AssistantError(CleanupError.noModel) }
            guard let key = account.flatMap(keys.key) else { throw AssistantError(CleanupError.noKey) }
            switch cloud {
            case .anthropic:
                return AnthropicAssistant(model: model, key: key)
            case .openAI:
                let effort = CleanupProvider.openAI.model(model)?.reasoningEffort
                return OpenAICompatibleAssistant(
                    baseURL: OpenAICompatibleCleanup.openAI, model: model, key: key, provider: cloud.name,
                    reasoningEffort: effort)
            }
        }
    }
}
