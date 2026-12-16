@preconcurrency import FluidAudio
import Foundation
import MorseCore
import MorseVoice

/// Kokoro-82M on this Mac, through FluidAudio's Core ML build: the assistant's voice.
/// Here, not in
/// `MorseVoice`, because only `MorseSpeech` imports FluidAudio.
///
/// Its files download once, from the Hugging Face commit Morse pins, and are checked
/// against Morse's own hashes before they're loaded.
/// Until then the app speaks with Apple's voice.
public actor KokoroVoice: TextToSpeech {
    public nonisolated let name = "Kokoro"
    /// American English, the voice FluidAudio ships as Kokoro's default.
    public static let voice = "af_heart"
    public static let sampleRate = Double(KokoroAneConstants.sampleRate)

    private let manager: KokoroAneManager
    private static let log = Log.make("voice")

    private init(manager: KokoroAneManager) {
        self.manager = manager
    }

    /// Downloads Kokoro if it isn't on this Mac yet (about 95 MB, once), checks it, and
    /// loads it. Throws `ModelDidntMatch` when the files aren't the pinned ones; the folder
    /// is then deleted so the next try downloads it again.
    public static func load() async throws -> KokoroVoice {
        try await load(verifying: true)
    }

    /// `verifying` is off only in `LiveVoiceTests` with `MORSE_VOICE_UNPINNED=1`, to fetch
    /// a new commit's files before `scripts/pin-models.py` writes their hashes.
    static func load(verifying: Bool) async throws -> KokoroVoice {
        let started = ContinuousClock.now
        try await download(verifying: verifying)
        let manager = KokoroAneManager(defaultVoice: voice, directory: models)
        try await manager.initialize()
        log.info("Kokoro ready in \(started.duration(to: .now).milliseconds, privacy: .public) ms")
        return KokoroVoice(manager: manager)
    }

    static func download(verifying: Bool = true) async throws {
        ParakeetSpeech.pinDownloads()
        for (pinned, folder) in pins { pinned.adopt(folder) }
        // Downloaded (if needed) from the pinned commit, checked against Morse's hashes,
        // and only then loaded: what `initialize` would fetch, fetched first.
        let repository = try await KokoroAneResourceDownloader.ensureModels(variant: .english, directory: models)
        _ = try await KokoroAneResourceDownloader.ensureVoicePack(voice, repoDirectory: repository)
        try await KokoroAneResourceDownloader.ensureG2PAssets(directory: models)
        _ = await KokoroAneResourceDownloader.ensureEnglishLexicon(directory: models)
        if verifying {
            for (pinned, folder) in pins { try pinned.verify(folder, model: "Kokoro") }
        }
    }

    /// Whether Kokoro's files are already on this Mac, so loading it downloads nothing.
    public static var isDownloaded: Bool { pins.allSatisfy { $0.pinned.mismatches(in: $0.folder).isEmpty } }

    /// Where FluidAudio keeps it: beside the speech models, not in its own TTS cache, so
    /// every model Morse pins is in one place.
    static let models = URL.applicationSupportDirectory.appendingPathComponent("FluidAudio/Models", isDirectory: true)
    /// Kokoro's two folders, and the pin each is checked against.
    static var pins: [(pinned: PinnedModel, folder: URL)] {
        [PinnedModel.kokoro, .kokoroPronunciation].map {
            ($0, models.appendingPathComponent($0.folder, isDirectory: true))
        }
    }

    public func speak(_ sentence: String) async throws -> SpokenAudio {
        let result = try await manager.synthesizeDetailed(text: sentence, voice: Self.voice)
        return SpokenAudio(samples: result.samples, sampleRate: Double(result.sampleRate))
    }
}

/// The voices that run on this Mac, by the user's pick (Settings → Assistant → Voice).
public enum LocalVoices {
    public static func load(_ voice: LocalVoice) async throws -> any TextToSpeech {
        switch voice {
        case .kokoro: try await KokoroVoice.load()
        }
    }
}
