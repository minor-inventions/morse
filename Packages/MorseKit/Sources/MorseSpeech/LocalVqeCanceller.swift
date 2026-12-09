@preconcurrency import FluidAudio
import Foundation
import MorseCore

/// LocalVQE v1.2 (Apache-2.0, 1.3M parameters) on this Mac through FluidAudio's Core ML
/// build: Morse's echo canceller in conversations on speakers
/// (docs/adr/0044-morse-cancels-its-own-echo-with-an-on-mac-model.md). Fed the plain mic and
/// what Morse played, it hands back the mic without Morse, 16 ms at a time, on the CPU
/// (about 5% of one core).
///
/// Its 5.3 MB of files download once, from the Hugging Face commit Morse pins, and are
/// checked against Morse's own hashes before they're loaded (docs/adr/0014-pinned-model-downloads.md).
/// Until then conversations use Apple's canceller (`Duplex`).
public final class LocalVqeCanceller: EchoCancelling {
    private let stream: LocalVqeStream
    private static let log = Log.make("audio")

    private init(stream: LocalVqeStream) {
        self.stream = stream
    }

    /// The 16 ms build: one Core ML call per 16 ms of audio, for live capture.
    static let config = LocalVqeConfig(variant: .v12, chunk: .realtime16ms, computeUnits: .cpuOnly)
    static let bundle = ModelNames.LocalVQE.modelFile(variant: config.variant, chunk: config.chunk)

    /// Where FluidAudio keeps it, beside the speech models.
    static let models = URL.applicationSupportDirectory.appendingPathComponent("FluidAudio/Models", isDirectory: true)
    static var folder: URL { models.appendingPathComponent(PinnedModel.echoCanceller.folder, isDirectory: true) }

    /// Whether the model is on this Mac and matches its pin, so loading it downloads nothing.
    public static var isDownloaded: Bool {
        FileManager.default.fileExists(atPath: folder.appendingPathComponent(bundle).path)
            && PinnedModel.echoCanceller.mismatches(in: folder).isEmpty
    }

    /// Downloads the model if it isn't on this Mac yet (5.3 MB, once), checks it, and loads
    /// it. Throws `ModelDidntMatch` when the files aren't the pinned ones; the folder is then
    /// deleted so the next try downloads it again.
    public static func load() async throws -> LocalVqeCanceller {
        let started = ContinuousClock.now
        try await download(into: models)
        try PinnedModel.echoCanceller.verify(folder, model: "echo canceller")
        let manager = try LocalVqeManager(config: config, modelDirectory: folder)
        let stream = try await manager.makeStream()
        log.info("echo canceller ready in \(started.duration(to: .now).milliseconds, privacy: .public) ms")
        return LocalVqeCanceller(stream: stream)
    }

    /// Fetches the 16 ms build into `parent`'s `localvqe` folder from the pinned commit, if
    /// it isn't there; nothing else from the repo. Nothing is loaded.
    static func download(into parent: URL) async throws {
        ParakeetSpeech.pinDownloads()
        let folder = parent.appendingPathComponent(PinnedModel.echoCanceller.folder, isDirectory: true)
        PinnedModel.echoCanceller.adopt(folder)
        try await ModelHub.download(
            .localVqe, to: parent, variant: ModelNames.LocalVQE.variantKey(variant: config.variant, chunk: config.chunk)
        )
    }

    /// A new conversation: forget everything the model heard in the last one.
    public func reset() async {
        try? await stream.reset()
    }

    public func cancel(mic: [Float], reference: [Float]) async throws -> [Float] {
        try await stream.enhance(mic: mic, reference: reference)
    }
}
