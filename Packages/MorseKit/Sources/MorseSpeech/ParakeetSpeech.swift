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
    private let log = Log.make("speech")

    private init(name: String, manager: AsrManager, decoderLayers: Int, ctcModels: CtcModels?) {
        self.name = name
        self.manager = manager
        self.decoderLayers = decoderLayers
        self.ctcModels = ctcModels
    }

    /// Downloads the model on first use (about 400 MB, plus 100 MB for the
    /// word checker), then loads it. `progress` gets 0...1 while downloading.
    /// `boosting: false` skips the word checker; word lists are then only
    /// applied as text replacements.
    public static func load(
        _ model: SpeechModel = .standard,
        boosting: Bool = true,
        progress: @escaping @Sendable (Double) -> Void = { _ in }
    ) async throws -> ParakeetSpeech {
        guard let version = version(of: model) else { throw Unsupported(model: model.name) }
        let share = boosting ? 0.8 : 1
        let models = try await AsrModels.downloadAndLoad(
            version: version,
            progressHandler: { progress($0.fractionCompleted * share) })
        let manager = AsrManager(config: .default)
        try await manager.loadModels(models)
        let layers = await manager.decoderLayerCount

        var ctcModels: CtcModels?
        if boosting {
            do {
                ctcModels = try await CtcModels.downloadAndLoad(
                    variant: .ctc110m,
                    progressHandler: { progress(share + $0.fractionCompleted * (1 - share)) })
            } catch {
                // Dictation still works without it; word lists apply as text only.
                Log.make("speech").error(
                    "word checker didn't load: \(error.localizedDescription, privacy: .public)")
            }
        }
        return ParakeetSpeech(name: model.name, manager: manager, decoderLayers: layers, ctcModels: ctcModels)
    }

    /// For `SpeechModels`: loads a model, reporting progress on the main actor.
    public static func loader(
        _ model: SpeechModel, progress: @escaping @MainActor @Sendable (Double) -> Void
    ) async throws -> any SpeechToText {
        try await load(model) { fraction in Task { @MainActor in progress(fraction) } }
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
                log.error("word checker failed to start: \(error.localizedDescription, privacy: .public)")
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

    /// What the word checker listens for: the spoken words of each entry.
    /// Spelled letters ("g h p r"), "dot" and "underscore" are left to the
    /// text step; the checker scores real words against the audio, so
    /// "app model dot swift" becomes "app model" and "swift".
    static func boostTerms(for words: WordList) -> [String] {
        var terms: [String] = []
        var seen = Set<String>()
        for entry in words.entries {
            var run: [Substring] = []
            func flush() {
                let term = run.joined(separator: " ")
                if term.count >= 4, seen.insert(term).inserted { terms.append(term) }
                run = []
            }
            for word in entry.said.split(separator: " ") {
                if word.count == 1 || word == "dot" || word == "underscore" { flush() } else { run.append(word) }
            }
            flush()
        }
        return terms
    }
}
