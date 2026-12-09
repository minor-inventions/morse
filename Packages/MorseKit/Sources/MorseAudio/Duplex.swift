import AVFoundation
import MorseCore
import os

/// One audio engine that plays Morse's voice and records the mic together, with Apple's voice
/// processing on (docs/adr/0040-a-conversation-keeps-a-few-turns-in-memory-liste.md, decision
/// 7). Voice processing cancels only what its own engine plays, so the voice has to go out
/// through here (`Speaker(through:)`) for the mic to hear the user without Morse. It also
/// lowers other apps' audio while it runs (ADR 0027's ducking).
///
/// On for the length of a conversation only, as the wake word listener's mic
/// (`WakeListener.use(_:)`), never for the all-day listener: it changes what the mic sounds
/// like and may take a moment to start. It needs the mic permission the wake word already has.
public final class Duplex: AudioSource, @unchecked Sendable {
    // @unchecked: the engine and its nodes are touched only under `lock`; the tap's block
    // only calls `deliver`, which is set before the engine starts.
    private let lock = NSLock()
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private var running = false
    private var voiceFormat: AVAudioFormat?
    /// Why the last start failed, for the log: a stage and an error code, nothing heard.
    public var failure: String? { lock.withLock { lastFailure } }
    private var lastFailure: String?
    private let log = Log.make("audio")
    /// Levels for the once-a-second log line while it runs.
    private let meter = Meter()

    public init() {
        engine.attach(player)
    }

    /// Whether the engine is up with voice processing on.
    public var isRunning: Bool { lock.withLock { running } }

    /// The mic side, for the wake word's listener: starts the engine with voice processing on
    /// and hands over what the mic hears, Morse's own voice taken out.
    public func start(_ deliver: @escaping @Sendable (AVAudioPCMBuffer, UInt64) -> Void) throws -> AVAudioFormat {
        try lock.withLock {
            let input = engine.inputNode
            do {
                try input.setVoiceProcessingEnabled(true)
            } catch {
                lastFailure = "voice processing \((error as NSError).code)"
                throw error
            }
            if #available(macOS 14.0, *) {
                input.voiceProcessingOtherAudioDuckingConfiguration = .init(
                    enableAdvancedDucking: true, duckingLevel: .default)
            }
            let format = input.outputFormat(forBus: 0)
            guard format.sampleRate > 0, format.channelCount > 0 else {
                lastFailure = "no mic"
                try? input.setVoiceProcessingEnabled(false)
                throw RecorderError.noMicrophone
            }
            let rate = format.sampleRate
            // Voice processing needs its input and output at one rate. A USB mic at 48 kHz with
            // a monitor's speakers at 44.1 kHz fails to start with -10875 unless the output
            // side is run at the mic's rate (the engine converts for the device).
            let device = engine.outputNode.outputFormat(forBus: 0)
            if let mixed = AVAudioFormat(standardFormatWithSampleRate: rate, channels: max(1, device.channelCount)) {
                engine.connect(engine.mainMixerNode, to: engine.outputNode, format: mixed)
            }
            let meter = meter
            let log = log
            meter.reset()
            input.installTap(onBus: 0, bufferSize: 1024, format: format) { chunk, when in
                if let line = meter.add(chunk) {
                    // Levels and counts only, for live tests.
                    log.info("duplex: \(line, privacy: .public)")
                }
                let start = when.isHostTimeValid ? when.hostTime : mach_absolute_time()
                deliver(chunk, start + AVAudioTime.hostTime(forSeconds: Double(chunk.frameLength) / rate))
            }
            // The player is connected before the engine starts, so the canceller knows the
            // output from the first sample. 24 kHz mono, Kokoro's rate, until a voice says.
            try connect(at: voiceFormat?.sampleRate ?? 24_000)
            engine.prepare()
            do {
                try engine.start()
            } catch {
                lastFailure =
                    "engine \((error as NSError).code), mic \(Int(rate)) Hz, output \(Int(device.sampleRate)) Hz"
                input.removeTap(onBus: 0)
                try? input.setVoiceProcessingEnabled(false)
                throw error
            }
            lastFailure = nil
            running = true
            // A format only.
            log.info(
                "duplex: on, mic at \(rate, privacy: .public) Hz, \(format.channelCount, privacy: .public) channels")
            return format
        }
    }

    public func stop() {
        lock.withLock {
            guard running else { return }
            running = false
            player.stop()
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
            try? engine.inputNode.setVoiceProcessingEnabled(false)
            log.info("duplex: off")
        }
    }

    /// The voice side, for `Speaker`: the player, connected at the voice's rate. Throws when
    /// the engine isn't running.
    public func voice(at sampleRate: Double) throws -> (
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

/// The mic's level under voice processing, per channel, summed up once a second.
final class Meter: @unchecked Sendable {
    // @unchecked: guarded by `lock`.
    private let lock = NSLock()
    private var energy: [Float] = []
    private var frames = 0
    private var seconds = 0.0

    func reset() { lock.withLock { (energy, frames, seconds) = ([], 0, 0) } }

    /// A log line once a second of audio: the loudest channel's level, and how many were silent.
    func add(_ chunk: AVAudioPCMBuffer) -> String? {
        guard let data = chunk.floatChannelData else { return nil }
        let format = chunk.format
        let channels = Int(format.channelCount)
        let count = Int(chunk.frameLength)
        var sums = [Float](repeating: 0, count: channels)
        for channel in 0..<channels {
            for frame in 0..<count {
                let value = format.isInterleaved ? data[0][frame * channels + channel] : data[channel][frame]
                sums[channel] += value * value
            }
        }
        return lock.withLock {
            if energy.count != channels {
                energy = sums
            } else {
                for index in 0..<channels { energy[index] += sums[index] }
            }
            frames += count
            seconds += Double(count) / format.sampleRate
            guard seconds >= 1 - 1e-6, frames > 0 else { return nil }
            let levels = energy.map { ($0 / Float(frames)).squareRoot() }
            let loudest = levels.indices.max { levels[$0] < levels[$1] } ?? 0
            let silent = levels.filter { $0 == 0 }.count
            (energy, frames, seconds) = ([], 0, 0)
            return String(
                format: "input level %.4f on channel %d of %d, %d silent", levels[loudest], loudest, channels, silent)
        }
    }
}
