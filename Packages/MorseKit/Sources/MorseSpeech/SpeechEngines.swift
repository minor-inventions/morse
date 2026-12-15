import Foundation

/// Picks the engine for a speech model, so the app and `just eval` load any model the
/// same way and never name a vendor module (ADR 0012).
public enum SpeechEngines {
    /// For `SpeechModels`: downloads (if needed) and loads `model` with its engine.
    public static func loader(
        _ model: SpeechModel, progress: @escaping @MainActor @Sendable (LoadStep) -> Void
    ) async throws -> any SpeechToText {
        try await load(model) { step in Task { @MainActor in progress(step) } }
    }

    /// `boosting` controls Parakeet's word checker. Cohere doesn't use it.
    public static func load(
        _ model: SpeechModel, boosting: Bool = true,
        progress: @escaping @Sendable (LoadStep) -> Void = { _ in }
    ) async throws -> any SpeechToText {
        switch model.engine {
        case .parakeet: try await ParakeetSpeech.load(model, boosting: boosting, progress: progress)
        case .cohere: try await CohereSpeech.load(model, progress: progress)
        }
    }
}
