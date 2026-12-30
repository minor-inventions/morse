import MorseText

/// Everything Morse knows about one speech model. A new model is one entry here and an engine
/// `SpeechEngines` can load.
public struct SpeechModel: Identifiable, Sendable {
    /// Stable, saved in preferences. Never rename one.
    public let id: String
    public let name: String
    /// One line on what it's for, shown under the name.
    public let purpose: String
    /// A few words on what sets it apart, beside its size.
    public let summary: String
    /// Rough download size.
    public let megabytes: Int
    /// Which engine runs it.
    public let engine: Engine
    /// Keeps up with people talking over each other (`just meeting-eval`). Other models lose whole
    /// sentences then.
    public let handlesMeetings: Bool
    /// What can be set beside it.
    public let option: Option?
    /// Its download.
    let pinned: PinnedModel

    public enum Engine: Sendable {
        /// Parakeet Unified on the GPU, through transcribe.cpp (`UnifiedSpeech`).
        case transcribeCpp
        /// Parakeet on the Neural Engine, through FluidAudio (`ParakeetSpeech`).
        case parakeet
        /// Cohere Transcribe 2 on the GPU, through MLX (`CohereSpeech`).
        case cohere
        case tinyASR
    }

    public enum Option: Sendable {
        /// `SpeechModels.ultraMode`
        case mode
        /// `SpeechModels.cohereLanguage`
        case language
    }

    public static let unified = SpeechModel(
        id: "parakeet-unified", name: "Parakeet Unified",
        purpose: "English. Drops “um”s and mishears fewer code words than Parakeet Clean.",
        summary: "More accurate in English", megabytes: 730, engine: .transcribeCpp, handlesMeetings: false,
        pinned: .unified)
    public static let clean = SpeechModel(
        id: "parakeet-clean", name: "Parakeet Clean",
        purpose: "English. Drops “um”s, false starts and repeated words.",
        summary: "Skips fillers and repeats", megabytes: 440, engine: .parakeet, handlesMeetings: false,
        pinned: .clean)
    public static let verbatim = SpeechModel(
        id: "parakeet-verbatim", name: "Parakeet Verbatim",
        purpose: "English, word for word, “um”s included.",
        summary: "Keeps fillers and repeats", megabytes: 430, engine: .parakeet, handlesMeetings: false,
        pinned: .verbatim)
    /// Its mode is `SpeechModels.ultraMode`.
    public static let ultra = SpeechModel(
        id: UltraMode.english.savedID, name: "Parakeet Ultra",
        purpose: "English and Multilingual modes.",
        summary: "English and Multilingual modes", megabytes: 630, engine: .parakeet, handlesMeetings: true,
        option: .mode, pinned: .ultra)
    public static let cohereNano = SpeechModel(
        id: "cohere-nano", name: "Cohere Nano",
        purpose: "14 languages. Best for fast speech and code words.",
        summary: "Fast speech and code terms", megabytes: 570, engine: .cohere, handlesMeetings: true,
        option: .language, pinned: .cohereNano)
    public static let tinyASR = SpeechModel(
        id: "tinyasr", name: "TinyASR",
        purpose: "English. Small download, less accurate than Parakeet Clean.",
        summary: "Lightweight English dictation", megabytes: 34, engine: .tinyASR, handlesMeetings: false,
        pinned: .tinyASR)

    /// In the order Settings lists them.
    public static let all: [SpeechModel] = [.unified, .clean, .verbatim, .ultra, .cohereNano, .tinyASR]
    public static let standard = SpeechModel.unified
    /// Every ID a preference or `--model` can hold.
    public static let savedIDs = all.map(\.id) + [UltraMode.multilingual.savedID]

    /// The model with this saved id, if it's still in the list.
    public init?(id: String) {
        let id = UltraMode(savedID: id) == nil ? id : UltraMode.english.savedID
        guard let model = Self.all.first(where: { $0.id == id }) else { return nil }
        self = model
    }

    private init(
        id: String, name: String, purpose: String, summary: String, megabytes: Int, engine: Engine,
        handlesMeetings: Bool, option: Option? = nil, pinned: PinnedModel
    ) {
        self.id = id
        self.name = name
        self.purpose = purpose
        self.summary = summary
        self.megabytes = megabytes
        self.engine = engine
        self.handlesMeetings = handlesMeetings
        self.option = option
        self.pinned = pinned
    }
}

extension SpeechModel: Hashable {
    public static func == (one: Self, other: Self) -> Bool { one.id == other.id }
    public func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

/// How Parakeet Ultra writes: with Morse's rules for English numbers, or as it comes, in 25 languages.
public enum UltraMode: String, CaseIterable, Sendable {
    case english, multilingual

    /// The modes used to be two models. Preferences still say which this way, so an older Morse can
    /// read them.
    var savedID: String { self == .english ? "parakeet-ultra" : "parakeet-multilingual" }

    init?(savedID: String) {
        guard let mode = Self.allCases.first(where: { $0.savedID == savedID }) else { return nil }
        self = mode
    }

    var summary: String { self == .english ? "Formats numbers & code" : "Works with 25 languages" }
    /// Ultra writes "2 minutes" and "8%" where Morse writes what was said, like Cohere, so English puts
    /// them back. The rules write English words, so Multilingual keeps its digits.
    var style: TextRules { self == .english ? .ultra : .none }
}
