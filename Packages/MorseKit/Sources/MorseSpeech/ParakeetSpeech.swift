@preconcurrency import FluidAudio
import Foundation
import MorseCore

/// Parakeet on the Neural Engine, through FluidAudio. The default is
/// Bark 3.0 Clean: English, and it drops "um", false starts and repeats.
/// The choices are listed in `SpeechModel`.
///
/// Word lists are applied with FluidAudio's vocabulary boosting: a second,
/// small speech model (Parakeet CTC 110M, about 100 MB) checks whether a
/// listed word fits the audio better than what Parakeet heard, and swaps it in.
public actor ParakeetSpeech: SpeechToText {
    public nonisolated let name: String
    private let manager: AsrManager
    private let decoderLayers: Int
    /// The word checker's model. Nil if boosting is off or it failed to load.
    private let ctcModels: CtcModels?
    /// Built for the last word list seen, and rebuilt only when the list changes.
    private var boosting: (terms: [String], session: VocabularyBoostingSession?)?
    private static let log = Log.make("speech")

    private init(name: String, manager: AsrManager, decoderLayers: Int, ctcModels: CtcModels?) {
        self.name = name
        self.manager = manager
        self.decoderLayers = decoderLayers
        self.ctcModels = ctcModels
    }

    /// Downloads the model on first use (about 400 MB, plus 100 MB for the
    /// word checker), then loads it. `progress` gets each step, 0...1 for the whole load.
    /// `boosting: false` skips the word checker; word lists are then only
    /// applied as text replacements.
    public static func load(
        _ model: SpeechModel = .standard,
        boosting: Bool = true,
        progress: @escaping @Sendable (LoadStep) -> Void = { _ in }
    ) async throws -> ParakeetSpeech {
        guard let version = version(of: model) else { throw Unsupported(model: model.name) }
        // FluidAudio's debug and info lines can include what was said (the word
        // checker logs each word it swaps). Morse never logs transcripts.
        AppLogger.minimumLevel = .warning
        let share = boosting ? 0.8 : 1
        let models = try await AsrModels.downloadAndLoad(
            version: version,
            progressHandler: { progress(step($0, from: 0, width: share, last: !boosting)) })
        let manager = AsrManager(config: .default)
        try await manager.loadModels(models)
        let layers = await manager.decoderLayerCount

        var ctcModels: CtcModels?
        if boosting {
            do {
                ctcModels = try await CtcModels.downloadAndLoad(
                    variant: .ctc110m,
                    progressHandler: { progress(step($0, from: share, width: 1 - share, last: true)) })
            } catch {
                // Dictation still works without it; word lists apply as text only.
                log.error(
                    "word checker didn't load: \(error.localizedDescription, privacy: .public)")
            }
        }
        return ParakeetSpeech(name: model.name, manager: manager, decoderLayers: layers, ctcModels: ctcModels)
    }

    /// For `SpeechModels`: loads a model, reporting progress on the main actor.
    public static func loader(
        _ model: SpeechModel, progress: @escaping @MainActor @Sendable (LoadStep) -> Void
    ) async throws -> any SpeechToText {
        try await load(model) { step in Task { @MainActor in progress(step) } }
    }

    /// One of FluidAudio's progress reports, as a share of the whole load. A model
    /// already on the Mac reports "downloading" with no files: that isn't a download.
    static func step(_ progress: DownloadProgress, from start: Double, width: Double, last: Bool) -> LoadStep {
        let downloading =
            switch progress.phase {
            case .listing: true
            case .downloading(_, let total): total > 0
            case .compiling: false
            }
        return LoadStep(fraction: start + progress.fractionCompleted * width, downloading: downloading, last: last)
    }

    static func supports(_ model: SpeechModel) -> Bool { version(of: model) != nil }

    /// Ultra is FluidAudio's recommended multilingual model: more accurate than
    /// v3 in every language it was measured on, at the same speed.
    private static func version(of model: SpeechModel) -> AsrModelVersion? {
        switch model {
        case .clean: .bark3Clean
        case .verbatim: .bark3
        case .multilingual: .ultra
        default: nil
        }
    }

    struct Unsupported: LocalizedError {
        let model: String
        var errorDescription: String? { "Parakeet can't run \(model)." }
    }

    public func transcribe(_ samples: [Float]) async throws -> String {
        try await transcribe(samples, words: .empty)
    }

    public func transcribe(_ samples: [Float], words: WordList) async throws -> String {
        let audio = Audio.padded(samples)
        var state = TdtDecoderState.make(decoderLayers: decoderLayers)
        let result = try await manager.transcribe(audio, decoderState: &state)
        var text = result.text

        // The preflight is a text check: the word checker only runs when
        // something Parakeet wrote looks like a listed word.
        if let session = await session(for: words), let timings = result.tokenTimings, !timings.isEmpty,
            session.hasCTCRescoringCandidates(text: text, tokenTimings: timings),
            let rescored = await session.rescore(text: text, tokenTimings: timings, audioSamples: audio),
            rescored.wasModified, Self.keepsNumbers(from: text, in: rescored.text)
        {
            text = rescored.text
        }
        return Transcript.clean(text)
    }

    /// Builds the word checker for a new list ahead of time: a few hundred
    /// terms take 100–200 ms, better spent while the user talks.
    public func prepare(words: WordList) async {
        _ = await session(for: words)
    }

    private func session(for words: WordList) async -> VocabularyBoostingSession? {
        guard let ctcModels else { return nil }
        let terms = Self.boostTerms(for: words)
        if let boosting, boosting.terms == terms { return boosting.session }
        var session: VocabularyBoostingSession?
        if !terms.isEmpty {
            do {
                session = try await VocabularyBoostingSession(
                    vocabulary: CustomVocabularyContext(terms: terms.map { CustomVocabularyTerm(text: $0) }),
                    ctcModels: ctcModels,
                    thresholds: Self.thresholds)
            } catch {
                Self.log.error("word checker failed to start: \(error.localizedDescription, privacy: .public)")
            }
        }
        boosting = (terms, session)
        return session
    }

    /// The checker swaps whole words, so a number stuck to a misheard word
    /// can go with it ("local host3000" → "local host"). Its fix is only
    /// kept when every digit survives.
    static func keepsNumbers(from heard: String, in rescored: String) -> Bool {
        heard.filter(\.isNumber) == rescored.filter(\.isNumber)
    }

    /// FluidAudio's defaults favour finding every listed word; in dictation a
    /// correctly heard word swapped for a listed one costs more than a miss.
    /// These are FluidAudio's suggested settings for dictation (its issue #967).
    static let thresholds = VocabularyBoostingSession.Thresholds(cbw: 0, minSimilarity: 0.7)

    /// What the word checker listens for: entries said as plain words, like
    /// "parakeet speech". Entries with spelled letters ("g h p r create"),
    /// "dot" or "underscore" are left to the spelling step: their pieces
    /// ("create", "swift") are ordinary words the checker would only get wrong.
    public static func boostTerms(for words: WordList) -> [String] {
        var seen = Set<String>()
        let terms = words.entries.map(\.said).filter { said in
            let parts = said.split(separator: " ")
            return said.count >= 4 && parts.allSatisfy { $0.count > 1 && $0 != "dot" && $0 != "underscore" }
                && seen.insert(said).inserted
        }
        return Array(terms.suffix(mostBoostTerms))
    }

    /// The checker's time grows with the number of terms, and a project can
    /// list hundreds. Lists are combined with the user's own words last, so
    /// keeping the last ones keeps theirs.
    public static let mostBoostTerms = 100
}
