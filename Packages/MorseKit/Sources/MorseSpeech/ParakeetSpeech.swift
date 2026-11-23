@preconcurrency import FluidAudio
import Foundation
import MorseCore

/// Parakeet on the Neural Engine, through FluidAudio. The default is
/// Bark 3.0 Clean: English, and it drops "um", false starts and repeats.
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
        progress: @escaping @Sendable (Double) -> Void = { _ in }
    ) async throws -> ParakeetSpeech {
        let models = try await AsrModels.downloadAndLoad(
            version: .bark3Clean,
            progressHandler: { progress($0.fractionCompleted) })
        let manager = AsrManager(config: .default)
        try await manager.loadModels(models)
        let layers = await manager.decoderLayerCount
        return ParakeetSpeech(name: "Parakeet (Bark 3 Clean)", manager: manager, decoderLayers: layers)
    }

    public func transcribe(_ samples: [Float]) async throws -> String {
        var state = TdtDecoderState.make(decoderLayers: decoderLayers)
        let result = try await manager.transcribe(Audio.padded(samples), decoderState: &state)
        return Transcript.clean(result.text)
    }
}
