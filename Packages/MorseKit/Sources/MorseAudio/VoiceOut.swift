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
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let reference: PlayedReference
    private var voiceFormat: AVAudioFormat?
    private var running = false

    init(reference: PlayedReference) {
        self.reference = reference
        engine.attach(player)
    }

    func start() throws {
        try lock.withLock {
            guard !running else { return }
            // 24 kHz mono, Kokoro's rate, until a voice says.
            try connect(at: voiceFormat?.sampleRate ?? 24_000)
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
            engine.prepare()
            do {
                try engine.start()
            } catch {
                mixer.removeTap(onBus: 0)
                throw error
            }
            running = true
        }
    }

    func stop() {
        lock.withLock {
            guard running else { return }
            running = false
            player.stop()
            engine.mainMixerNode.removeTap(onBus: 0)
            engine.stop()
        }
    }

    /// The player, connected at the voice's rate, for `Speaker`.
    func voice(at sampleRate: Double) throws -> (
        engine: AVAudioEngine, player: AVAudioPlayerNode, format: AVAudioFormat
    ) {
        try lock.withLock {
            guard running else { throw RecorderError.noMicrophone }
            if voiceFormat?.sampleRate != sampleRate { try connect(at: sampleRate) }
            guard let voiceFormat else { throw RecorderError.unsupportedFormat }
            return (engine, player, voiceFormat)
        }
    }

    /// Under `lock`.
    private func connect(at sampleRate: Double) throws {
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1) else {
            throw RecorderError.unsupportedFormat
        }
        engine.disconnectNodeOutput(player)
        engine.connect(player, to: engine.mainMixerNode, format: format)
        voiceFormat = format
    }
}
