@preconcurrency import FluidAudio
import Foundation
import MorseCore

/// The other Parakeet-family models FluidAudio runs (`fa-<name>`), on Core ML, with no word
/// checker, so they compare with `parakeet-plain` (Morse's Parakeet Ultra without it;
/// `bark-3.0` Clean, now only `fa-bark3-clean`, in results up to 2026-12-30).
/// Research only (docs/research/speech-landscape.md): FluidAudio downloads them itself from
/// its default repos, unpinned, into its own cache. The app pins and checks every model it
/// ships; one of these would need that first.
struct ParakeetFamily: LocalEngine {
    static let versions: [String: AsrModelVersion] = [
        "fa-v2": .v2,
        "fa-v3": .v3,
        "fa-ultra": .ultra,
        "fa-redux": .redux,
        "fa-phonon2": .phonon2,
        "fa-phonon25": .phonon25,
        "fa-bark3": .bark3,
        "fa-bark3-clean": .bark3Clean,
    ]

    static func handles(_ provider: String) -> Bool { versions[provider] != nil }

    let manager: AsrManager
    let layers: Int

    static func load(_ provider: String) async throws -> ParakeetFamily {
        guard let version = versions[provider] else { throw CocoaError(.featureUnsupported) }
        let directory = try await AsrModels.download(version: version)
        let models = try await AsrModels.load(from: directory, version: version)
        let manager = AsrManager(config: .default)
        try await manager.loadModels(models)
        return ParakeetFamily(manager: manager, layers: await manager.decoderLayerCount)
    }

    func run(samples: [Float], wav: URL) async throws -> LocalRun {
        let started = ContinuousClock.now
        var state = TdtDecoderState.make(decoderLayers: layers)
        let result = try await manager.transcribe(Audio.padded(samples), decoderState: &state)
        return LocalRun(text: result.text, final: ms(started.duration(to: .now)))
    }
}
