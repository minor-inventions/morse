import Foundation

/// Picks the engine for a speech model, so the app and `just eval` load any model the
/// same way and never name a vendor module (ADR 0012).
public enum SpeechEngines {
    /// For `SpeechModels`: downloads (if needed) and loads `model` with its engine.
    public static func loader(
        _ model: SpeechModel, progress: @escaping @MainActor @Sendable (LoadStep) -> Void
    ) async throws -> any SpeechToText {
        switch model.engine {
        case .parakeet: try await ParakeetSpeech.loader(model, progress: progress)
        case .cohere: try await CohereSpeech.loader(model, progress: progress)
        }
    }

    /// Loads `model` outside the app. `boosting` only matters to Parakeet's word checker.
    public static func load(_ model: SpeechModel, boosting: Bool = true) async throws -> any SpeechToText {
        switch model.engine {
        case .parakeet: try await ParakeetSpeech.load(model, boosting: boosting)
        case .cohere: try await CohereSpeech.load(model)
        }
    }
}
