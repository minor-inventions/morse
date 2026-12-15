@preconcurrency import AVFoundation
import Foundation
import MorseCore

/// Where spoken audio goes. The real one plays through the Mac's output; tests use a fake
/// that records what it was given.
public protocol AudioOutput: Sendable {
    /// Queues one sentence's audio to play after what's already queued. Returns once it's
    /// queued, not once it's played.
    func play(_ audio: SpokenAudio) async throws
    /// The same, and `started` is called when this audio begins to play: at once when
    /// nothing is playing, else when what's ahead of it ends. Marks are drawn then (ADR 0028).
    func play(_ audio: SpokenAudio, started: @escaping @Sendable () -> Void) async throws
    /// Waits until everything queued has played, or `stop` was called.
    func drain() async
    /// Stops at once and drops whatever is queued.
    func stop() async
}

extension AudioOutput {
    /// For outputs that can't tell: as soon as it's queued.
    public func play(_ audio: SpokenAudio, started: @escaping @Sendable () -> Void) async throws {
        try await play(audio)
        started()
    }
}

/// An engine Morse's voice can play through instead of its own: `Duplex`, which records the
/// mic in the same engine so its echo canceller hears what's played (ADR 0040). Given the
/// voice's sample rate, returns the running engine, its player and the player's format.
public typealias VoiceRoute =
    @Sendable (Double) throws -> (
        engine: AVAudioEngine, player: AVAudioPlayerNode, format: AVAudioFormat
    )

/// Plays sentences one after another through an `AVAudioEngine`, the voice's only route
/// out. Opens no microphone: its own engine's input is never touched. Built for one answer
/// and thrown away after it. Given a `VoiceRoute`, it plays through that engine instead, and
/// stopping stops only its own sound.
@MainActor
public final class Speaker: AudioOutput {
    private var engine = AVAudioEngine()
    private var player = AVAudioPlayerNode()
    /// Playing through `route`'s engine, which isn't ours to stop.
    private var shared = false
    private let route: VoiceRoute?
    /// Done once `route`'s engine has started or failed to: the first sentence waits for it,
    /// so the whole answer goes out one way.
    private let ready: Task<Bool, Never>?
    private var format: AVAudioFormat?
    /// Sentences queued and not yet played.
    private var queued = 0
    private var waiting: [CheckedContinuation<Void, Never>] = []
    /// For each sentence queued behind the one playing, in order: what to call when it starts.
    private var starts: [(audio: SpokenAudio, started: @Sendable () -> Void)] = []
    private var current: (audio: SpokenAudio, start: ContinuousClock.Instant)?

    /// Read the sentence that has started, never a queued sentence or the microphone.
    public var playbackLoudness: Float {
        guard let current, !muted else { return 0 }
        let time = current.start.duration(to: .now).components
        let seconds = Double(time.seconds) + Double(time.attoseconds) / 1e18
        return current.audio.playbackLoudness(at: seconds) * player.volume
    }
    private var stopped = false
    /// `muted`: plays at zero volume, for timing the whole path without a sound.
    private let muted: Bool

    public nonisolated init(muted: Bool = false, through route: VoiceRoute? = nil, ready: Task<Bool, Never>? = nil) {
        self.muted = muted
        self.route = route
        self.ready = ready
    }

    /// Someone may be talking over the answer (ADR 0040): a third of the volume, or back.
    public func duck(_ on: Bool) {
        player.volume = on ? 1.0 / 3 : 1
    }

    public func play(_ audio: SpokenAudio) async throws {
        try await play(audio, started: {})
    }

    public func play(_ audio: SpokenAudio, started: @escaping @Sendable () -> Void) async throws {
        guard !stopped, !audio.samples.isEmpty else { return }
        if format == nil, let ready { _ = await ready.value }
        guard !stopped else { return }
        let format = try start(at: audio.sampleRate)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(audio.samples.count))
        else { return }
        buffer.frameLength = buffer.frameCapacity
        audio.samples.withUnsafeBufferPointer { samples in
            buffer.floatChannelData![0].update(from: samples.baseAddress!, count: samples.count)
        }
        let playsNow = queued == 0
        if !playsNow { starts.append((audio, started)) }
        queued += 1
        player.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack) { [weak self] _ in
            Task { @MainActor in self?.played() }
        }
        if !player.isPlaying { player.play() }
        if playsNow {
            current = (audio, .now)
            started()
        }
    }

    /// Waits for everything queued to play, then lets the audio device go.
    public func drain() async {
        if queued > 0, !stopped { await withCheckedContinuation { waiting.append($0) } }
        if queued == 0, !shared { engine.stop() }
    }

    public func stop() async {
        stopped = true
        player.stop()
        player.volume = 1
        if !shared { engine.stop() }
        queued = 0
        current = nil
        starts = []
        release()
    }

    /// The engine, running at the voice's rate. Mono float, connected straight to the
    /// main mixer, which converts to the output device's format.
    private func start(at sampleRate: Double) throws -> AVAudioFormat {
        if let format, format.sampleRate == sampleRate, engine.isRunning { return format }
        if let route, format == nil || shared, let route = try? route(sampleRate) {
            // The shared engine is already running; only the player is ours. Until it is,
            // this answer plays through its own engine.
            (engine, player, format, shared) = (route.engine, route.player, route.format, true)
            player.volume = muted ? 0 : 1
            return route.format
        }
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1) else {
            throw CocoaError(.featureUnsupported)
        }
        if self.format == nil { engine.attach(player) }
        engine.disconnectNodeOutput(player)
        engine.connect(player, to: engine.mainMixerNode, format: format)
        engine.mainMixerNode.outputVolume = muted ? 0 : 1
        engine.prepare()
        try engine.start()
        self.format = format
        return format
    }

    private func played() {
        guard queued > 0 else { return }
        queued -= 1
        // The one played has ended, so the next has begun.
        if starts.isEmpty {
            current = nil
        } else {
            let next = starts.removeFirst()
            current = (next.audio, .now)
            next.started()
        }
        if queued == 0 { release() }
    }

    private func release() {
        let waiting = waiting
        self.waiting = []
        for continuation in waiting { continuation.resume() }
    }
}

extension SpokenAudio {
    /// A 50 ms window at the playback cursor. The final partial window ends at the last sample.
    func playbackLoudness(at seconds: Double) -> Float {
        guard seconds >= 0, seconds < self.seconds else { return 0 }
        let start = Int(seconds * sampleRate)
        let end = min(samples.count, start + Int(sampleRate / 20))
        return Audio.loudness(Array(samples[start..<end]))
    }
}
