@preconcurrency import FluidAudio
import Foundation
import MorseCore
import MorseText

/// Parakeet on the Neural Engine, through FluidAudio. The default is
/// Bark 3.0 Clean: English, and it drops "um", false starts and repeats.
/// The choices are listed in `SpeechModel`.
///
/// Word lists are applied with FluidAudio's vocabulary boosting: a second,
/// small speech model (Parakeet CTC 110M, about 100 MB) checks whether a
/// listed word fits the audio better than what Parakeet heard, and swaps it in.
public actor ParakeetSpeech: SpeechToText {
    public nonisolated let name: String
    /// How this model writes, turned into Morse's way (`SpeechToText.style`). Parakeet
    /// Clean's way is Morse's; Ultra writes numbers as digits, as Cohere does.
    public nonisolated let style: TextRules
    private let manager: AsrManager
    private let decoderLayers: Int
    /// The word checker's model. Nil if boosting is off or it failed to load.
    private let ctcModels: CtcModels?
    /// Built for the last word list seen, and rebuilt only when the list changes.
    private var boosting: (terms: [String], check: WordCheck?)?
    private static let log = Log.make("speech")

    private init(name: String, style: TextRules, manager: AsrManager, decoderLayers: Int, ctcModels: CtcModels?) {
        self.name = name
        self.style = style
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
        let share = boosting ? 0.8 : 1
        let report: ProgressHandler = { progress(step($0, from: 0, width: share, last: !boosting)) }
        let directory = try await download(version, name: model.downloadModel.name, report: report)
        let models = try await AsrModels.load(from: directory, version: version, progressHandler: report)
        let manager = AsrManager(config: .default)
        try await manager.loadModels(models)
        let layers = await manager.decoderLayerCount

        var ctcModels: CtcModels?
        if boosting {
            do {
                let report: ProgressHandler = { progress(step($0, from: share, width: 1 - share, last: true)) }
                let pinned = PinnedModel.wordChecker
                pinned.adopt(folder(of: pinned, near: CtcModels.defaultCacheDirectory(for: .ctc110m)))
                let directory = try await CtcModels.download(variant: .ctc110m, progressHandler: report)
                try pinned.verify(folder(of: pinned, near: directory), model: "the word checker")
                ctcModels = try await CtcModels.load(from: directory, variant: .ctc110m, progressHandler: report)
            } catch {
                // Dictation still works without it; word lists apply as text only.
                log.error(
                    "word checker didn't load: \(error.localizedDescription, privacy: .public)")
            }
        }
        return ParakeetSpeech(
            name: model.name, style: style(of: model), manager: manager, decoderLayers: layers, ctcModels: ctcModels)
    }

    /// Loads a model that's already on this Mac, for text only, and never goes online: `load` would
    /// download whatever is missing, damaged or won't open. `cache` is for tests.
    public static func loadInstalled(_ model: SpeechModel, cache: URL? = nil) async throws -> ParakeetSpeech {
        guard let version = version(of: model) else { throw Unsupported(model: model.name) }
        AppLogger.minimumLevel = .warning
        let pinned = pinnedModel(for: version)
        let directory = folder(of: pinned, near: cache ?? AsrModels.defaultCacheDirectory(for: version))
        guard pinned.isPresent(in: directory) else { throw NotInstalled(model: model.downloadModel.name) }
        try pinned.verify(directory, model: model.downloadModel.name)
        let manager = AsrManager(config: .default)
        try await manager.loadModels(AsrModels.loadLocal(from: directory, version: version))
        return ParakeetSpeech(
            name: model.name, style: style(of: model), manager: manager,
            decoderLayers: await manager.decoderLayerCount, ctcModels: nil)
    }

    struct NotInstalled: LocalizedError {
        let model: String
        var errorDescription: String? { "\(model) isn't on this Mac." }
    }

    static func download(_ model: SpeechModel, progress: @escaping @Sendable (LoadStep) -> Void) async throws {
        guard let version = version(of: model) else { throw Unsupported(model: model.name) }
        _ = try await download(version, name: model.downloadModel.name) {
            progress(step($0, from: 0, width: 1, last: true))
        }
    }

    private static func download(_ version: AsrModelVersion, name: String, report: @escaping ProgressHandler)
        async throws -> URL
    {
        // FluidAudio's debug and info lines can include what was said (the word
        // checker logs each word it swaps). Morse never logs transcripts.
        AppLogger.minimumLevel = .warning
        pinDownloads()
        // Downloaded (if needed) from the pinned commit, checked against Morse's hashes,
        // and only then loaded.
        let pinned = pinnedModel(for: version)
        pinned.adopt(folder(of: pinned, near: AsrModels.defaultCacheDirectory(for: version)))
        let directory = try await AsrModels.download(version: version, progressHandler: report)
        try pinned.verify(folder(of: pinned, near: directory), model: name)
        return directory
    }

    /// Every model download comes from Hugging Face itself (not a mirror named in the
    /// environment) at the commit Morse pinned, never `main` (`PinnedModel`).
    static func pinDownloads() {
        ModelRegistry.baseURL = huggingFace
        ModelRegistry.revisionOverrides = PinnedModel.revisions
    }

    /// Where models download from, set in code so `REGISTRY_URL` in the environment
    /// can't move it (docs/security/threat-model.md, section 5).
    static let huggingFace = "https://huggingface.co"

    static func pinnedModel(for version: AsrModelVersion) -> PinnedModel {
        switch version {
        case .bark3: .verbatim
        case .ultra: .multilingual
        default: .clean
        }
    }

    /// For tests, which don't link FluidAudio: each choice's pinned model, and the
    /// repository and folder FluidAudio uses for it. They must agree.
    static func pinning(_ model: SpeechModel) -> (pinned: PinnedModel, repo: String, folder: String)? {
        guard let version = version(of: model) else { return nil }
        let repo: Repo =
            switch version {
            case .bark3: .bark3
            case .ultra: .parakeetUltra
            default: .bark3Clean
            }
        // The folder as FluidAudio itself works it out for this version.
        return (
            pinnedModel(for: version), repo.remotePath,
            AsrModels.defaultCacheDirectory(for: version).lastPathComponent
        )
    }

    /// For tests: the word checker's pinned model, repository and folder, as above.
    static var wordCheckerPinning: (pinned: PinnedModel, repo: String, folder: String) {
        (
            .wordChecker, Repo.parakeetCtc110m.remotePath,
            CtcModels.defaultCacheDirectory(for: .ctc110m).lastPathComponent
        )
    }

    /// For `MORSE_LIVE_MODELS=1` tests: downloads the word checker into `parent` from
    /// the pinned commit, and returns the files that don't match Morse's hashes.
    static func downloadWordChecker(into parent: URL) async throws -> [String] {
        pinDownloads()
        let folder = parent.appendingPathComponent(PinnedModel.wordChecker.folder, isDirectory: true)
        let directory = try await CtcModels.download(to: folder, variant: .ctc110m)
        return PinnedModel.wordChecker.mismatches(in: self.folder(of: .wordChecker, near: directory))
    }

    /// For tests: where FluidAudio will download from, and at which commits.
    static var registry: (base: String, revisions: [String: String]) {
        (ModelRegistry.baseURL, ModelRegistry.revisionOverrides)
    }

    /// A pinned model's folder, next to the folder FluidAudio named (as FluidAudio finds it).
    static func folder(of pinned: PinnedModel, near directory: URL) -> URL {
        directory.deletingLastPathComponent().appendingPathComponent(pinned.folder, isDirectory: true)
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
        case .multilingual, .ultra: .ultra
        default: nil
        }
    }

    /// Ultra writes "2 minutes" and "8%" where Morse writes what was said, like Cohere,
    /// so the English entry puts them back. Multilingual keeps its digits: the
    /// rules write English words.
    static func style(of model: SpeechModel) -> TextRules {
        model == .ultra ? .ultra : .none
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
        if let check = await check(for: words), let timings = result.tokenTimings, !timings.isEmpty,
            let corrected = await check.corrected(text: text, tokenTimings: timings, audio: audio),
            Self.keepsMatches(from: text, in: corrected, words: words)
        {
            text = corrected
        }
        return Transcript.clean(text)
    }

    /// Builds the word checker for a new list ahead of time: a few hundred
    /// terms take 100–200 ms, better spent while the user talks.
    public func prepare(words: WordList) async {
        _ = await check(for: words)
    }

    private func check(for words: WordList) async -> WordCheck? {
        guard let ctcModels else { return nil }
        let terms = Self.boostTerms(for: words)
        if let boosting, boosting.terms == terms { return boosting.check }
        var check: WordCheck?
        if !terms.isEmpty {
            do {
                let session = try await VocabularyBoostingSession(
                    vocabulary: CustomVocabularyContext(terms: terms.map { CustomVocabularyTerm(text: $0) }),
                    ctcModels: ctcModels,
                    thresholds: Self.thresholds)
                check = WordCheck(session: session, similarity: Self.similarity)
            } catch {
                Self.log.error("word checker failed to start: \(error.localizedDescription, privacy: .public)")
            }
        }
        boosting = (terms, check)
        return check
    }

    /// Use the dictionary's own matched spans. A partial name or an unlisted
    /// near miss must still be eligible for a correction.
    private static func matchedNames(_ revision: Revision) -> [String] {
        revision.changes.compactMap { change in
            guard let range = Range(NSRange(change.range), in: revision.text) else { return nil }
            let value = revision.text[range]
            let parts = value.split(whereSeparator: \.isWhitespace)
            guard parts.count > 1, parts.allSatisfy({ $0.first?.isUppercase == true && $0.allSatisfy(\.isLetter) })
            else { return nil }
            return String(value)
        }
    }

    /// A whole-word correction can drop a number ("local host3000") or trade
    /// one project file for another. A suffix like ".swift" alone can still
    /// belong to a longer name the checker is fixing.
    static func keepsMatches(from heard: String, in rescored: String, words: WordList) -> Bool {
        guard heard.filter(\.isNumber) == rescored.filter(\.isNumber) else { return false }
        // Keep already matched names in order, including repeated mentions.
        // A different name can still be introduced elsewhere in the sentence.
        let revision = words.revise(heard)
        let original = revision.text
        let matched = matchedNames(revision)
        let hasFile = original.dropLast().contains(".")
        guard hasFile || !matched.isEmpty else { return true }
        lazy var proposed = words.revise(rescored)
        func preserves(_ required: [String], in candidates: [String]) -> Bool {
            var remaining = required[...]
            for candidate in candidates where candidate == remaining.first { remaining.removeFirst() }
            return remaining.isEmpty
        }
        if !matched.isEmpty, !preserves(matched, in: matchedNames(proposed)) { return false }
        guard hasFile else { return true }

        let names = Set(words.entries.lazy.map(\.written).filter { $0.dropFirst().contains(".") })

        // Prefer the longest listed name at each position. A shorter name may
        // occur inside a different file, including one introduced by rescoring.
        func files(_ text: String) -> [String] {
            func joined(_ c: Character?) -> Bool {
                guard let c else { return false }
                return c.isLetter || c.isNumber || "_+-".contains(c)
            }
            let ranges = names.filter { text.contains($0) }.flatMap { text.ranges(of: $0) }
            let matches =
                ranges
                .filter { range in
                    let start = text[..<range.lowerBound].last
                    let end = text[range.upperBound...]
                    guard !joined(start), start != ".", !joined(end.first) else { return false }
                    return end.first != "." || !joined(end.dropFirst().first)
                }
                .sorted {
                    $0.lowerBound == $1.lowerBound ? $0.upperBound > $1.upperBound : $0.lowerBound < $1.lowerBound
                }
            var next = text.startIndex
            var result: [String] = []
            for range in matches where range.lowerBound >= next {
                result.append(String(text[range]))
                next = range.upperBound
            }
            return result
        }

        let required = files(original)
        return required.isEmpty || preserves(required, in: files(proposed.text))
    }

    /// FluidAudio's defaults favour finding every listed word; in dictation a
    /// correctly heard word swapped for a listed one costs more than a miss.
    /// These are FluidAudio's suggested settings for dictation (its issue #967).
    static let thresholds = VocabularyBoostingSession.Thresholds(cbw: 0, minSimilarity: similarity)
    static let similarity: Float = 0.7

    /// What the word checker listens for: entries said as plain words, like
    /// "parakeet speech". Entries with spelled letters ("g h p r create"),
    /// "dot" or "underscore" are left to the spelling step: their pieces
    /// ("create", "swift") are ordinary words the checker would only get wrong.
    public static func boostTerms(for words: WordList) -> [String] {
        let terms = words.entries.map(\.said).filter { said in
            let parts = said.split(separator: " ")
            return said.count >= 4 && parts.allSatisfy { $0.count > 1 && $0 != "dot" && $0 != "underscore" }
        }
        return Array(terms.suffix(mostBoostTerms))
    }

    /// The checker's time grows with the number of terms, and a project can
    /// list hundreds. Lists are combined with the user's own words last, so
    /// keeping the last ones keeps theirs.
    public static let mostBoostTerms = 100
}
