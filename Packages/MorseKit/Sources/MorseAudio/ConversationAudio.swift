import AVFoundation
import MorseCore
import os

/// The mic and the voice for the length of a conversation, with Morse's own voice taken
/// out of the mic (ADR 0040, decision 7; ADR 0044). The mic side is the wake listener's
/// (`WakeListener.use(_:)`); the voice side is where `Speaker` plays. Two kinds: Apple's
/// voice processing (`Duplex`) and an on-Mac model (`ModelCancelledAudio`).
public protocol ConversationAudio: AudioSource {
    /// "apple" or "model", for the log.
    var kind: String { get }
    /// Whether the mic side is up.
    var isRunning: Bool { get }
    /// Why it stopped working or didn't start, for the log: a stage and an error code.
    var failure: String? { get }
    /// The voice side, for `Speaker`: the running engine, a player and its format, at the
    /// voice's sample rate. Throws when it isn't running.
    func voice(at sampleRate: Double) throws -> (
        engine: AVAudioEngine, player: AVAudioPlayerNode, format: AVAudioFormat
    )
}

extension Duplex: ConversationAudio {
    public var kind: String { "apple" }
}

/// The plain mic through an on-Mac echo canceller, and Morse's voice through an engine of
/// its own whose mixer feeds the canceller what played
/// (docs/adr/0044-morse-cancels-its-own-echo-with-an-on-mac-model.md, decisions 1 to 3).
/// Unlike `Duplex`, the mic and the speakers each keep their own device and rate, nothing
/// changes how the mic sounds, and other apps' audio isn't lowered.
///
/// For conversations on speakers only, and only while the wake word already has the mic
/// open, so it opens no new mic and asks for no permission.
public final class ModelCancelledAudio: ConversationAudio, @unchecked Sendable {
    // @unchecked: `mic` and `running` are touched only under `lock`.
    private let lock = NSLock()
    private let canceller: any EchoCancelling
    private let makeMic: () -> any AudioSource
    private let reference = PlayedReference()
    private let out: VoiceOut
    private var mic: CancelledMic?
    private var running = false
    private var lastFailure: String?
    private let log = Log.make("audio")

    public var kind: String { "model" }

    /// `mic`: the plain mic in the app; recorded clips in tests.
    public init(canceller: any EchoCancelling, mic: @escaping () -> any AudioSource = { Microphone() }) {
        self.canceller = canceller
        self.makeMic = mic
        self.out = VoiceOut(reference: reference)
    }

    public var isRunning: Bool { lock.withLock { running && mic?.failure == nil } }

    public var failure: String? { lock.withLock { lastFailure ?? mic?.failure } }

    public func start(_ deliver: @escaping @Sendable (AVAudioPCMBuffer, UInt64) -> Void) throws -> AVAudioFormat {
        try lock.withLock {
            do {
                try out.start()
            } catch {
                lastFailure = "output \((error as NSError).code)"
                throw error
            }
            let mic = CancelledMic(mic: makeMic(), reference: reference, canceller: canceller)
            let format: AVAudioFormat
            do {
                format = try mic.start(deliver)
            } catch {
                lastFailure = "mic \((error as NSError).code)"
                out.stop()
                throw error
            }
            self.mic = mic
            lastFailure = nil
            running = true
            log.info("echo canceller: on, the plain mic through the model")
            return format
        }
    }

    public func stop() {
        let mic: CancelledMic? = lock.withLock {
            guard running else { return nil }
            running = false
            defer { self.mic = nil }
            return self.mic
        }
        guard let mic else { return }
        mic.stop()
        out.stop()
        reference.clear()
        log.info("echo canceller: off")
    }

    public func voice(at sampleRate: Double) throws -> (
        engine: AVAudioEngine, player: AVAudioPlayerNode, format: AVAudioFormat
    ) {
        guard lock.withLock({ running }) else { throw RecorderError.noMicrophone }
        return try out.voice(at: sampleRate)
    }
}
