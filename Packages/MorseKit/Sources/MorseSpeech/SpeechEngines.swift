import Foundation

/// Picks the engine for a speech model, so the app and `just eval` load any model the
/// same way and never name a vendor module.
public enum SpeechEngines {
    /// For `SpeechModels`: downloads (if needed) and loads `model` with its engine.
    public static func loader(
        _ model: SpeechModel, progress: @escaping @MainActor @Sendable (LoadStep) -> Void
    ) async throws -> any SpeechToText {
        try await load(model) { step in Task { @MainActor in progress(step) } }
    }

    /// `boosting` controls Parakeet's word checker, and the words Parakeet Unified and TinyASR favor. Cohere doesn't use it.
    public static func load(
        _ model: SpeechModel, boosting: Bool = true,
        progress: @escaping @Sendable (LoadStep) -> Void = { _ in }
    ) async throws -> any SpeechToText {
        switch model.engine {
        case .transcribeCpp: try await UnifiedSpeech.load(boosting: boosting, progress: progress)
        case .tinyASR: try await TinySpeech.load(boosting: boosting, progress: progress)
        case .parakeet: try await ParakeetSpeech.load(model, boosting: boosting, progress: progress)
        case .cohere: try await CohereSpeech.load(model, progress: progress)
        }
    }

    /// For the tools: what dictation runs when its preference holds `id`, one of `SpeechModel.savedIDs`.
    public static func load(id: String, boosting: Bool = true) async throws -> any SpeechToText {
        guard let model = SpeechModel(id: id) else { throw ParakeetSpeech.Unsupported(model: id) }
        let engine = try await load(model, boosting: boosting)
        return UltraMode(savedID: id).map { UltraSpeech(base: engine, mode: $0) } ?? engine
    }

    static func download(_ model: SpeechModel, progress: @escaping @Sendable (LoadStep) -> Void) async throws {
        switch model.engine {
        case .transcribeCpp: _ = try await UnifiedSpeech.download(store: CohereSpeech.store, progress: progress)
        case .tinyASR: _ = try await TinySpeech.download(store: CohereSpeech.store, progress: progress)
        case .parakeet: try await ParakeetSpeech.download(model, progress: progress)
        case .cohere: _ = try await CohereSpeech.download(store: CohereSpeech.store, progress: progress)
        }
    }
}
