@preconcurrency import FluidAudio
import Foundation
import MorseCore

/// Parakeet on the Neural Engine, through FluidAudio. The default is
/// Bark 3.0 Clean: English, and it drops "um", false starts and repeats.
/// The choices are listed in `SpeechModel`.
public actor ParakeetSpeech: SpeechToText {
    public nonisolated let name: String
    private let manager: AsrManager
    private let decoderLayers: Int

    private init(name: String, manager: AsrManager, decoderLayers: Int) {
        self.name = name
        self.manager = manager
        self.decoderLayers = decoderLayers
    }

    /// Downloads the model on first use (about 400 MB), then loads it.
    /// `progress` gets 0...1 while downloading.
    public static func load(
        _ model: SpeechModel = .standard,
        progress: @escaping @Sendable (Double) -> Void = { _ in }
    ) async throws -> ParakeetSpeech {
        guard let version = version(of: model) else { throw Unsupported(model: model.name) }
        let models = try await AsrModels.downloadAndLoad(
            version: version,
            progressHandler: { progress($0.fractionCompleted) })
        let manager = AsrManager(config: .default)
        try await manager.loadModels(models)
        let layers = await manager.decoderLayerCount
        return ParakeetSpeech(name: model.name, manager: manager, decoderLayers: layers)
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
        var state = TdtDecoderState.make(decoderLayers: decoderLayers)
        let result = try await manager.transcribe(Audio.padded(samples), decoderState: &state)
        return Transcript.clean(result.text)
    }
}
