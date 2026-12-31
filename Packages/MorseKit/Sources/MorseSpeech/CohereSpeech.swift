import Foundation
import MLX
import MLXAudioSTT
import MorseCore
import MorseModels
import MorseText

/// Cohere Transcribe 2 Nano on the GPU, through MLX (mlx-audio-swift). English unless told
/// otherwise (`speaking`), in its
/// "clean" mode, which drops "um"s and repeated words.
///
/// It hears code words and fast speech better than Parakeet, but can't be steered toward
/// a word list: the list still writes words the user's way after it. It also writes in its
/// own style (numbers as digits, "PyTest"); `style` turns that into Morse's.
public actor CohereSpeech: PicksLanguage {
    public nonisolated let name: String
    private let model: CohereTranscribe2Model
    private static let log = Log.make("speech")

    /// The language is always said explicitly: on clips under 3 s, letting the model guess
    /// costs it accuracy (the model card). Never verbose: mlx-audio prints the transcript then.
    static func parameters(_ language: String = "en") -> STTGenerateParameters {
        STTGenerateParameters(maxTokens: 1024, temperature: 0, verbose: false, language: language)
    }
    static var languages: [String] { CohereTranscribe2Model.languages }
    static let options = CohereTranscribe2Options(transcriptMode: .clean)

    private init(name: String, model: sending CohereTranscribe2Model) {
        self.name = name
        self.model = model
    }

    /// Switched away from: the weights go once nothing holds them, and the buffers MLX kept
    /// for reuse with them. Metal hands the memory back a moment later.
    deinit {
        Task.detached {
            try? await Task.sleep(for: .milliseconds(500))
            MLX.Memory.clearCache()
        }
    }

    /// Buffers MLX keeps to reuse between dictations. Without a limit it keeps what it
    /// likes; with none at all a dictation took twice as long (p50 85–90 ms against 47–65).
    /// 128 MB was as fast as no limit over 300 dictations.
    static let cacheLimit = 128 << 20

    public nonisolated var style: TextRules { .cohere }
    public nonisolated var language: String? { "en" }

    /// Where Morse keeps the models it downloads itself: `~/Library/Application Support/Morse/Models`.
    public static let store = URL.applicationSupportDirectory.appending(
        path: "Morse/Models", directoryHint: .isDirectory)

    /// Downloads the model on first use (about 570 MB) from its pinned commit, checks every
    /// file against Morse's hashes, then loads it and runs it once so the first dictation
    /// isn't the slow one. `progress` gets each step, 0...1 for the whole load.
    public static func load(
        _ model: SpeechModel = .cohereNano, store: URL = store,
        progress: @escaping @Sendable (LoadStep) -> Void = { _ in }
    ) async throws -> CohereSpeech {
        guard model.engine == .cohere else { throw ParakeetSpeech.Unsupported(model: model.name) }
        let folder = try await download(store: store, progress: progress)
        MLX.Memory.cacheLimit = cacheLimit
        let loaded = try await CohereTranscribe2Model.fromModelDirectory(folder)
        let speech = CohereSpeech(name: model.name, model: loaded)
        await speech.warmUp()
        progress(LoadStep(fraction: 1, downloading: false))
        return speech
    }

    static func download(store: URL, progress: @escaping @Sendable (LoadStep) -> Void) async throws -> URL {
        let model = SpeechModel.cohereNano
        let pinned = PinnedModel.cohereNano
        let folder = store.appending(path: pinned.folder, directoryHint: .isDirectory)
        try await prepare(pinned, in: folder, model: model.name, progress: progress) { download in
            log.info("downloading \(model.id, privacy: .public): \(download.files.count) files")
            try await download.run(into: folder) { fraction in
                progress(LoadStep(fraction: fraction * 0.9, downloading: true))
            }
        }
        return folder
    }

    /// A complete repair plan also verifies a cache hit. After downloading, check the
    /// entire model again, including the files that were already in the cache.
    static func prepare(
        _ pinned: PinnedModel, in folder: URL, model: String,
        digest: (URL) -> String? = PinnedModel.sha256,
        progress: (LoadStep) -> Void = { _ in },
        download: (ModelDownload) async throws -> Void
    ) async throws {
        let needed = try wanted(pinned, in: folder, model: model, digest: digest)
        let opening = LoadStep(fraction: 0.9, downloading: false)
        guard !needed.isEmpty else {
            progress(opening)
            return
        }
        let files = needed.map { ModelDownload.File(path: $0, size: pinned.files[$0]!.size) }
        try await download(ModelDownload(repo: pinned.repo, revision: pinned.revision, files: files))
        progress(opening)
        try pinned.verify(folder, model: model, digest: digest)
        let absent = missing(pinned, in: folder)
        guard absent.isEmpty else { throw ModelDidntMatch(model: model, files: absent) }
    }

    /// Removes unknown files and returns the pinned files that need to be downloaded.
    private static func wanted(
        _ pinned: PinnedModel, in folder: URL, model: String, digest: (URL) -> String?
    ) throws -> [String] {
        let wrong = pinned.mismatches(in: folder, digest: digest)
        guard wrong != ["(no files)"] else { return pinned.files.keys.sorted() }
        for path in wrong where pinned.files[path] == nil {
            do {
                try FileManager.default.removeItem(at: folder.appending(path: path))
            } catch CocoaError.fileNoSuchFile {
                continue
            } catch {
                try? FileManager.default.removeItem(at: folder)
                throw ModelDidntMatch(model: model, files: [path])
            }
        }
        return (Set(missing(pinned, in: folder)).union(wrong.filter { pinned.files[$0] != nil })).sorted()
    }

    private static func missing(_ pinned: PinnedModel, in folder: URL) -> [String] {
        pinned.files.keys.filter { PinnedModel.size(of: folder.appending(path: $0)) == nil }.sorted()
    }

    /// The first run on the GPU sets up its shaders: about 4 s the first time on a Mac,
    /// then ~0.1 s once macOS has cached them. Done here, off the dictation path.
    private func warmUp() {
        let second = [Float](repeating: 0, count: Audio.sampleRate)
        _ = try? model.generate(audio: MLXArray(second), generationParameters: Self.parameters(), options: Self.options)
        MLX.Memory.clearCache()
    }

    public func transcribe(_ samples: [Float]) async throws -> String {
        try transcribe(samples, language: "en")
    }

    fileprivate func transcribe(_ samples: [Float], language: String) throws -> String {
        let output = try model.generate(
            audio: MLXArray(samples), generationParameters: Self.parameters(language), options: Self.options)
        return Transcript.clean(output.text)
    }

    /// The same model, listening for another language: a two-letter code, or "auto" to guess each time.
    public nonisolated func speaking(_ language: String) -> any SpeechToText {
        CohereInLanguage(base: self, spoken: language)
    }
}

private struct CohereInLanguage: SpeechToText {
    let base: CohereSpeech
    let spoken: String
    var name: String { base.name }
    var language: String? { spoken == "auto" ? nil : spoken }
    /// The rules write English words.
    var style: TextRules { spoken == "en" ? base.style : .none }

    func transcribe(_ samples: [Float]) async throws -> String {
        try await base.transcribe(samples, language: spoken)
    }
}
