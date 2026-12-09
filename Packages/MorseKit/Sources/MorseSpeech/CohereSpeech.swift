import Foundation
import MLX
import MLXAudioSTT
import MorseCore
import MorseModels

/// Cohere Transcribe 2 Nano on the GPU, through MLX (mlx-audio-swift). English, in its
/// "clean" mode, which drops "um"s and repeated words as Parakeet Clean does
/// (docs/adr/0030-cohere-nano-runs-on-mlx-in-morsespeech-as-a-spee.md).
///
/// It hears code words and fast speech better than Parakeet, but can't be steered toward
/// a word list: the list still writes words the user's way after it. It also writes in its
/// own style (numbers as digits, "PyTest"); `style` turns that into Morse's.
public actor CohereSpeech: SpeechToText {
    public nonisolated let name: String
    private let model: CohereTranscribe2Model
    private static let log = Log.make("speech")

    /// English, said explicitly: on clips under 3 s, letting the model guess the language
    /// costs it accuracy (the model card). Never verbose: mlx-audio prints the transcript then.
    static let parameters = STTGenerateParameters(maxTokens: 1024, temperature: 0, verbose: false, language: "en")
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
        let pinned = PinnedModel.cohereNano
        let folder = store.appending(path: pinned.folder, directoryHint: .isDirectory)
        let needed = wanted(pinned, in: folder)
        if !needed.isEmpty {
            let download = ModelDownload(
                repo: pinned.repo, revision: pinned.revision,
                files: needed.map { ModelDownload.File(path: $0, size: pinned.files[$0]!.size) })
            log.info("downloading \(model.id, privacy: .public): \(needed.count) files")
            try await download.run(into: folder) { fraction in
                progress(LoadStep(fraction: fraction * 0.9, downloading: true))
            }
        }
        progress(LoadStep(fraction: 0.9, downloading: false))
        // Checked on every load, not only after a download: what's loaded is what Morse shipped.
        try pinned.verify(folder, model: model.name)
        guard wanted(pinned, in: folder).isEmpty else {
            throw ModelDidntMatch(model: model.name, files: missing(pinned, in: folder))
        }
        MLX.Memory.cacheLimit = cacheLimit
        let loaded = try await CohereTranscribe2Model.fromModelDirectory(folder)
        let speech = CohereSpeech(name: model.name, model: loaded)
        await speech.warmUp()
        progress(LoadStep(fraction: 1, downloading: false))
        return speech
    }

    /// For `SpeechModels`: loads a model, reporting progress on the main actor.
    public static func loader(
        _ model: SpeechModel, progress: @escaping @MainActor @Sendable (LoadStep) -> Void
    ) async throws -> any SpeechToText {
        try await load(model) { step in Task { @MainActor in progress(step) } }
    }

    /// The pinned files that aren't in `folder` as Morse shipped them, and any file there
    /// Morse doesn't know is deleted. Empty when the model is ready to load.
    static func wanted(_ pinned: PinnedModel, in folder: URL) -> [String] {
        let wrong = Set(pinned.mismatches(in: folder))
        for path in wrong where pinned.files[path] == nil && path != "(no files)" {
            try? FileManager.default.removeItem(at: folder.appending(path: path))
        }
        return (Set(missing(pinned, in: folder)).union(wrong.filter { pinned.files[$0] != nil })).sorted()
    }

    static func missing(_ pinned: PinnedModel, in folder: URL) -> [String] {
        pinned.files.keys.filter { !FileManager.default.fileExists(atPath: folder.appending(path: $0).path) }.sorted()
    }

    /// The first run on the GPU sets up its shaders: about 4 s the first time on a Mac,
    /// then ~0.1 s once macOS has cached them. Done here, off the dictation path.
    private func warmUp() {
        let second = [Float](repeating: 0, count: Audio.sampleRate)
        _ = try? model.generate(audio: MLXArray(second), generationParameters: Self.parameters, options: Self.options)
        MLX.Memory.clearCache()
    }

    public func transcribe(_ samples: [Float]) async throws -> String {
        let output = try model.generate(
            audio: MLXArray(samples), generationParameters: Self.parameters, options: Self.options)
        return Transcript.clean(output.text)
    }
}
