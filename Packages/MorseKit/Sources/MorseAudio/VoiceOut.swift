import AVFoundation
import MorseCore

/// Morse's voice out through an engine of its own, with a tap on its mixer that writes what
/// went out, at 16 kHz with host times, into a `PlayedReference` for the echo canceller
/// (docs/adr/0044-morse-cancels-its-own-echo-with-an-on-mac-model.md, decision 3). The tap is
/// after the player's volume, so a dip to a third is in the reference too.
///
/// Output only: its input node is never touched, so it opens no mic.
final class VoiceOut: @unchecked Sendable {
    // @unchecked: the engine and its nodes are touched only under `lock`; the tap's block
    // only uses `reference` and its own converter.
    private let lock = NSLock()
    private let playback = ConversationPlayer()
    private let reference: PlayedReference

    init(reference: PlayedReference) {
        self.reference = reference
    }

    func start() throws {
        try lock.withLock {
            guard !playback.isRunning else { return }
            let engine = playback.engine
            try playback.prepare()
            let mixer = engine.mainMixerNode
            let format = mixer.outputFormat(forBus: 0)
            guard format.sampleRate > 0, let resampler = Resampler(from: format) else {
                throw RecorderError.unsupportedFormat
            }
            let converter = resampler
            let reference = reference
            let rate = format.sampleRate
            mixer.installTap(onBus: 0, bufferSize: 1024, format: format) { chunk, when in
                let samples = converter.convert(chunk)
                // When this chunk was rendered; without a host time, now less its length.
                let start =
                    when.isHostTimeValid
                    ? when.hostTime
                    : mach_absolute_time() - AVAudioTime.hostTime(forSeconds: Double(chunk.frameLength) / rate)
                reference.add(samples, at: start)
            }
            try playback.start(tapping: mixer)
        }
    }

    func stop() { lock.withLock { playback.stop() } }

    /// The player, connected at the voice's rate, for `Speaker`.
    func voice(at sampleRate: Double) throws -> (
        engine: AVAudioEngine, player: AVAudioPlayerNode, format: AVAudioFormat
    ) {
        try lock.withLock { try playback.voice(at: sampleRate) }
    }
}

/// One per conversation engine. Its owner holds the lock during setup, playback changes and teardown.
final class ConversationPlayer {
    let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private var tap: AVAudioNode?
    var isRunning: Bool { tap != nil }
    private var format: AVAudioFormat?

    init() { engine.attach(player) }

    /// Always reconnect on restart. Use Kokoro's mono rate until a voice asks for another.
    func prepare() throws { try connectToMixer(at: format?.sampleRate ?? 24_000) }

    /// Take responsibility for removing the owner's tap, even if the engine fails to start.
    func start(tapping node: AVAudioNode) throws {
        engine.prepare()
        do {
            try engine.start()
            tap = node
        } catch {
            node.removeTap(onBus: 0)
            throw error
        }
    }

    func stop() {
        guard let tap else { return }
        self.tap = nil
        player.stop()
        tap.removeTap(onBus: 0)
        engine.stop()
    }

    func voice(at sampleRate: Double) throws -> (
        engine: AVAudioEngine, player: AVAudioPlayerNode, format: AVAudioFormat
    ) {
        guard isRunning else { throw RecorderError.noMicrophone }
        if format?.sampleRate != sampleRate { try connectToMixer(at: sampleRate) }
        guard let format else { throw RecorderError.unsupportedFormat }
        return (engine, player, format)
    }

    private func connectToMixer(at sampleRate: Double) throws {
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1) else {
            throw RecorderError.unsupportedFormat
        }
        engine.disconnectNodeOutput(player)
        engine.connect(player, to: engine.mainMixerNode, format: format)
        self.format = format
    }
}
