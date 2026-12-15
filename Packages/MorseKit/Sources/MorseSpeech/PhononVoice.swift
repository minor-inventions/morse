@preconcurrency import FluidAudio
import Foundation
import MorseCore

/// Gradium's Phonon 31m on this Mac, through FluidAudio's Core ML build: the second voice
/// on this Mac, beside Kokoro (docs/adr/0034-users-pick-speech-providers-with-their-own-keys.md).
/// It speaks in 80 ms pieces as it makes them, so an answer starts almost at once.
///
/// Its files download once, from the Hugging Face commit Morse pins, and are checked
/// against Morse's own hashes before they're loaded (docs/adr/0014-pinned-model-downloads.md).
public actor PhononVoice: TextToSpeech {
    public nonisolated let name = "Phonon"
    public static let sampleRate = Double(PocketTtsConstants.audioSampleRate)

    private let manager: PocketTtsSmallManager
    private static let log = Log.make("voice")

    private init(manager: PocketTtsSmallManager) {
        self.manager = manager
    }

    /// Downloads Phonon if it isn't on this Mac yet (about 170 MB, once), checks it, and
    /// loads it. Throws `ModelDidntMatch` when the files aren't the pinned ones; the folder
    /// is then deleted so the next try downloads it again.
    public static func load() async throws -> PhononVoice {
        try await load(verifying: true)
    }

    /// `verifying` is off only in `LiveVoiceTests` with `MORSE_VOICE_UNPINNED=1`, to fetch
    /// a new commit's files before `scripts/pin-models.py` writes their hashes.
    static func load(verifying: Bool) async throws -> PhononVoice {
        let started = ContinuousClock.now
        let pack = try await download(verifying: verifying)
        let manager = PocketTtsSmallManager(model: .phonon31m)
        try await manager.load(from: pack)
        log.info("Phonon ready in \(started.duration(to: .now).milliseconds, privacy: .public) ms")
        return PhononVoice(manager: manager)
    }

    static func download(verifying: Bool = true) async throws -> URL {
        ParakeetSpeech.pinDownloads()
        PinnedModel.phonon.adopt(folder)
        // Downloaded (if needed) from the pinned commit, checked against Morse's hashes,
        // and only then loaded.
        let pack = try await PocketTtsSmallDownloader.ensurePack(.phonon31m, directory: root)
        if verifying { try PinnedModel.phonon.verify(pack, model: "Phonon") }
        return pack
    }

    /// Whether Phonon's files are already on this Mac, so loading it downloads nothing.
    public static var isDownloaded: Bool { PinnedModel.phonon.mismatches(in: folder).isEmpty }

    /// FluidAudio puts the pack under `<root>/Models/`: beside the speech models and Kokoro.
    static let root = URL.applicationSupportDirectory.appendingPathComponent("FluidAudio", isDirectory: true)
    static var folder: URL {
        root.appendingPathComponent("Models/\(PinnedModel.phonon.folder)", isDirectory: true)
    }

    public func speak(_ sentence: String) async throws -> SpokenAudio {
        var samples: [Float] = []
        for try await piece in stream(sentence) { samples += piece.samples }
        return SpokenAudio(samples: samples, sampleRate: Self.sampleRate)
    }

    /// Each 80 ms frame as it's made. Cancelling the reader stops the model.
    public nonisolated func stream(_ sentence: String) -> AsyncThrowingStream<SpokenAudio, any Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let session = try await manager.makeSession()
                    session.enqueue(sentence)
                    session.finish()
                    try await withTaskCancellationHandler {
                        for try await frame in session.frames {
                            try Task.checkCancellation()
                            continuation.yield(SpokenAudio(samples: frame.samples, sampleRate: Self.sampleRate))
                        }
                    } onCancel: {
                        Task { await session.cancel() }
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

/// The voices that run on this Mac, by the user's pick (Settings → Assistant → Voice).
public enum LocalVoices {
    public static func load(_ voice: LocalVoice) async throws -> any TextToSpeech {
        switch voice {
        case .kokoro: try await KokoroVoice.load()
        case .phonon: try await PhononVoice.load()
        }
    }
}
