import Foundation

/// A speech model the user can pick in Settings. The list is data: adding a
/// model is a new entry here, not a change to the UI.
public struct SpeechModel: Identifiable, Hashable, Sendable {
    /// Stable, saved in preferences. Never rename one.
    public let id: String
    public let name: String
    /// One line on what it's for, shown under the name.
    public let purpose: String
    /// Rough download size.
    public let megabytes: Int
    /// Which engine runs it.
    public let engine: Engine

    public enum Engine: Sendable {
        /// Parakeet on the Neural Engine, through FluidAudio (`ParakeetSpeech`).
        case parakeet
        /// Cohere Transcribe 2 on the GPU, through MLX (`CohereSpeech`).
        case cohere
    }

    public static let clean = SpeechModel(
        id: "parakeet-clean", name: "Parakeet Clean",
        purpose: "English. Drops “um”s, false starts and repeated words.", megabytes: 440)
    public static let verbatim = SpeechModel(
        id: "parakeet-verbatim", name: "Parakeet Verbatim",
        purpose: "English, word for word, “um”s included.", megabytes: 430)
    public static let multilingual = SpeechModel(
        id: "parakeet-multilingual", name: "Parakeet Multilingual",
        purpose: "25 European languages, English included.", megabytes: 630)
    public static let cohereNano = SpeechModel(
        id: "cohere-nano", name: "Cohere Nano",
        purpose: "English. Best for fast speech and code words.", megabytes: 570, engine: .cohere)
    /// Parakeet Ultra in English, with Morse's rules for how it writes numbers (ADR 0034).
    /// The same files as Multilingual, so picking one after the other downloads nothing.
    public static let ultra = SpeechModel(
        id: "parakeet-ultra", name: "Parakeet Ultra",
        purpose: "English. On trial: hears code words better.", megabytes: 630)

    public static let all: [SpeechModel] = [.clean, .verbatim, .multilingual, .cohereNano, .ultra]
    public static let standard = SpeechModel.clean

    /// The model with this saved id, if it's still in the list.
    public init?(id: String) {
        guard let model = Self.all.first(where: { $0.id == id }) else { return nil }
        self = model
    }

    private init(id: String, name: String, purpose: String, megabytes: Int, engine: Engine = .parakeet) {
        self.id = id
        self.name = name
        self.purpose = purpose
        self.megabytes = megabytes
        self.engine = engine
    }
}
