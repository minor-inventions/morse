import AVFoundation
import MorseAudio
import MorseCore
import os

/// The wake word was heard.
public struct Wake: Sendable, Equatable {
    /// Host time (`mach_absolute_time`) just after the audio that crossed the threshold.
    public let at: UInt64
    public let score: Float
    /// How loud the room was in the seconds before (RMS, the quieter quarter of them),
    /// for telling a pause from the room's own noise (`DictationEnd`).
    public let background: Float
}

/// Listens for the wake word while the setting is on (docs/adr/0020-wake-word-in-the-app.md).
///
/// The mic stays open, so macOS shows its orange dot the whole time. What it hears goes
/// to the detector and into a rolling buffer of `keep` seconds in memory, overwritten as
/// it goes. Nothing is saved, logged or sent, and the buffer is emptied when listening
/// stops and after every dictation.
///
/// A dictation doesn't open the mic a second time: `Recorder` records from `handOff(from:)`,
/// which first replays the buffer from a moment before the phrase ended, so words said
/// straight after it aren't lost, then passes live audio on. The detector rests until the
/// hand-over stops.
public final class WakeListener: @unchecked Sendable {
    // @unchecked: every `var` below is touched only under `lock`, except `resampler`,
    // `levels` and `detector` calls, which happen only on `queue`.
    private let lock = NSLock()
    private let queue = DispatchQueue(label: "fyi.savi.morse.wake", qos: .userInitiated)
    private let detector: any WakeDetector
    private var threshold: Float
    private let makeMic: () -> any AudioSource
    /// In place of `makeMic`'s mic for now: the conversation's duplex engine (ADR 0040).
    private var chosen: (any AudioSource)?
    private let onWake: @Sendable (Wake) -> Void
    private let log = Log.make("wake")

    /// Listening was asked for: the watchdog reopens the mic while this is true.
    private var wanted = false
    private var mic: (any AudioSource)?
    private var format: AVAudioFormat?
    private var buffer: RollingBuffer<AVAudioPCMBuffer>
    private var detecting = false
    private var handOff: HandOff?
    private var lastHeard: UInt64 = 0
    /// The last chunk that wasn't all exact zeros.
    private var lastSound: UInt64 = 0
    private var watchdog: DispatchSourceTimer?

    /// The last few seconds' loudness, one value per chunk with its length: `loudness(last:)`.
    private var recent: [(seconds: Double, level: Float)] = []

    private var resampler: Resampler?
    /// Loudness of the last couple of seconds, one value per chunk: `Wake.background`.
    private var levels: [Float] = []

    /// How much audio is held, in seconds. ADR 0018 said about 2 s; 3 s leaves 1.5 s of
    /// slack behind `preRoll` for a late detection or a busy main thread, so the start of
    /// the phrase, and the word after it, are always still there (ADR 0020).
    public static let keep = 3.0
    /// How far before the moment the phrase was heard a dictation starts: far enough back
    /// to take in the whole phrase, which Parakeet then writes out and `SpokenEdges` cuts.
    /// Measured (research/wake-word/stage, `follow`): with no reach back, the word said
    /// straight after the phrase was lost in 33% of clips; with 1.5 s, in 3%, and word
    /// errors matched the sentence said alone. Shorter reaches leave a piece of the phrase
    /// that's written as a stray word ("this", "harvest").
    public static let preRoll = 1.5

    public init(
        detector: any WakeDetector, threshold: Float, keep: Double = WakeListener.keep,
        mic: @escaping () -> any AudioSource = { Microphone() }, onWake: @escaping @Sendable (Wake) -> Void
    ) {
        self.detector = detector
        self.threshold = threshold
        self.makeMic = mic
        self.onWake = onWake
        self.buffer = RollingBuffer(keep: keep)
    }

    public var isListening: Bool { lock.withLock { wanted && mic != nil } }

    /// How loud the last `seconds` were (RMS of the chunks' levels), while the detector
    /// listens; 0 when nothing was heard. For the follow-up window (`FollowUp`, ADR 0040).
    public func loudness(last seconds: Double) -> Float {
        lock.withLock {
            var total = 0.0
            var sum: Float = 0
            var count = 0
            for chunk in recent.reversed() where total < seconds {
                total += chunk.seconds
                sum += chunk.level * chunk.level
                count += 1
            }
            return count == 0 ? 0 : (sum / Float(count)).squareRoot()
        }
    }

    /// The room's level over the last couple of seconds, as `Wake.background` has it.
    public var background: Float {
        lock.withLock {
            let sorted = recent.map(\.level).sorted()
            return sorted.isEmpty ? 0 : sorted[sorted.count / 4]
        }
    }

    /// Seconds of audio held right now. Never more than `keep` plus one chunk.
    public var heldSeconds: Double { lock.withLock { buffer.seconds } }

    /// Opens the mic and starts listening. Does nothing if already listening.
    public func start() throws {
        try lock.withLock {
            guard mic == nil else { return }
            try openMic()
            wanted = true
            detecting = true
        }
        startWatchdog()
    }

    /// Closes the mic and forgets everything held. A dictation recording from `handOff`
    /// keeps the mic until it's done; then it closes.
    public func stop() {
        let mic: (any AudioSource)? = lock.withLock {
            wanted = false
            watchdog?.cancel()
            watchdog = nil
            detecting = false
            guard handOff == nil else { return nil }
            return closeMic()
        }
        // Outside the lock: stopping waits for a chunk on its way, whose delivery takes the lock.
        mic?.stop()
        queue.async { [self] in restDetector() }
    }

    /// Under `lock`: forgets the mic and everything held, and returns the mic to stop
    /// outside the lock.
    private func closeMic() -> (any AudioSource)? {
        defer { self.mic = nil }
        format = nil
        handOff?.deliver = nil
        handOff = nil
        buffer.clear()
        detecting = false
        return self.mic
    }

    /// Listens for the phrase again after a wake that started nothing.
    public func resume() {
        lock.withLock {
            guard mic != nil, handOff == nil else { return }
            detecting = true
        }
    }

    /// An audio source for `Recorder`: the buffered audio that ends after host time `time`,
    /// then live audio, in the mic's own format. From `start` to `stop` the detector rests;
    /// after `stop` the buffer is emptied and listening starts afresh.
    public func handOff(from time: UInt64) -> any AudioSource { HandOff(listener: self, from: time) }

    // MARK: - Mic

    /// The score a wake needs from now on: higher while Morse plays through speakers with
    /// the canceller on, so its own voice doesn't wake it (ADR 0040).
    public func require(_ threshold: Float) {
        lock.withLock { self.threshold = threshold }
    }

    /// Listens through `source` from now on (nil: the usual mic), closing the one in use.
    /// Not while a dictation records from the listener: false then, and nothing changes. If
    /// `source` won't start, the usual mic opens again and this returns false.
    @discardableResult public func use(_ source: (any AudioSource)?) -> Bool {
        let old: (any AudioSource)?? = lock.withLock {
            guard wanted, handOff == nil, chosen !== source else { return nil }
            chosen = source
            defer { mic = nil }
            format = nil
            buffer.clear()
            return .some(mic)
        }
        guard let old else { return false }
        // Outside the lock, as in `stop()`.
        old?.stop()
        let opened: Bool = lock.withLock {
            guard wanted, mic == nil else { return false }
            if (try? openMic()) != nil { return true }
            chosen = nil
            try? openMic()
            return false
        }
        queue.async { [self] in restDetector() }
        return opened
    }

    /// What the mic heard since host time `time`, at 16 kHz mono, from what's held (at most
    /// `keep` seconds): for hearing what was said over an answer (`BargeIn`). Nothing is kept.
    public func samples(since time: UInt64) -> [Float] {
        let (chunks, format): ([AVAudioPCMBuffer], AVAudioFormat?) = lock.withLock {
            (buffer.since(time).map(\.chunk), format)
        }
        guard let format, let resampler = Resampler(from: format) else { return [] }
        return chunks.flatMap { resampler.convert($0) } + resampler.flush()
    }

    /// Under `lock`.
    private func openMic() throws {
        let mic = chosen ?? makeMic()
        let format = try mic.start { [weak self] chunk, end in
            // The source hands each chunk over once and never touches it again.
            nonisolated(unsafe) let chunk = chunk
            self?.heard(chunk, end: end)
        }
        guard Resampler(from: format) != nil else {
            mic.stop()
            throw RecorderError.unsupportedFormat
        }
        self.mic = mic
        self.format = format
        lastHeard = mach_absolute_time()
        lastSound = lastHeard
        queue.async { [self] in
            resampler = Resampler(from: format)
            levels = []
        }
    }

    private func heard(_ chunk: AVAudioPCMBuffer, end: UInt64) {
        guard let copy = chunk.copy() as? AVAudioPCMBuffer else { return }
        nonisolated(unsafe) let held = copy
        let seconds = Double(chunk.frameLength) / chunk.format.sampleRate
        var forward: (@Sendable (AVAudioPCMBuffer, UInt64) -> Void)?
        var listening = false
        let sound = !Audio.allZero(chunk)
        lock.withLock {
            guard mic != nil else { return }
            buffer.append(held, end: end, seconds: seconds)
            lastHeard = mach_absolute_time()
            if sound { lastSound = lastHeard }
            forward = handOff?.deliver
            listening = detecting && handOff == nil
        }
        forward?(held, end)
        guard listening else { return }
        queue.async { [self] in detect(in: held, end: end) }
    }

    /// On `queue`.
    private func detect(in chunk: AVAudioPCMBuffer, end: UInt64) {
        guard let resampler else { return }
        let samples = resampler.convert(chunk)
        let level = Audio.loudness(samples)
        levels.append(level)
        let seconds = Double(samples.count) / Double(Audio.sampleRate)
        lock.withLock {
            recent.append((seconds, level))
            if recent.count > 60 { recent.removeFirst(recent.count - 60) }
        }
        if levels.count > 40 { levels.removeFirst(levels.count - 40) }
        let score: Float
        do {
            score = try detector.score(samples)
        } catch {
            log.error("wake word detector failed: \(error.localizedDescription, privacy: .public)")
            return
        }
        let fire = lock.withLock {
            guard score >= threshold, detecting, handOff == nil else { return false }
            detecting = false
            return true
        }
        guard fire else { return }
        let sorted = levels.sorted()
        let background = sorted.isEmpty ? 0 : sorted[sorted.count / 4]
        // A score only: never what was said.
        log.info("wake word heard, score \(score, format: .fixed(precision: 2), privacy: .public)")
        onWake(Wake(at: end, score: score, background: background))
    }

    /// On `queue`: the detector and level history start over.
    private func restDetector() {
        detector.reset()
        levels = []
        lock.withLock { recent = [] }
        if let format = lock.withLock({ format }) { resampler = Resampler(from: format) }
    }

    /// The audio engine stops without a word when the input device changes (AirPods
    /// connecting, a USB mic unplugged). No audio for 3 s while listening: open it again.
    private func startWatchdog() {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 1, repeating: 1, leeway: .milliseconds(200))
        timer.setEventHandler { [weak self] in self?.checkMic() }
        lock.withLock {
            watchdog?.cancel()
            watchdog = timer
        }
        timer.resume()
    }

    private func checkMic() {
        var why = MicHealth.noAudio
        let stale: (any AudioSource)?? = lock.withLock {
            guard wanted, handOff == nil else { return nil }
            let now = mach_absolute_time()
            if mic != nil {
                guard
                    let health = MicHealth.check(
                        sinceChunk: AVAudioTime.seconds(forHostTime: now - lastHeard),
                        sinceSound: AVAudioTime.seconds(forHostTime: now - lastSound))
                else { return nil }
                why = health
            }
            defer { mic = nil }
            buffer.clear()
            return .some(mic)
        }
        guard let stale else { return }
        // Outside the lock, as in `stop()`.
        stale?.stop()
        let reopened: Bool = lock.withLock {
            guard wanted, mic == nil else { return false }
            do {
                try openMic()
                return true
            } catch {
                log.error("wake word: mic didn't reopen: \(error.localizedDescription, privacy: .public)")
                return false  // tried again in a second
            }
        }
        if reopened {
            log.info("wake word: \(why.rawValue, privacy: .public) for 3 s, reopened the mic")
            restDetector()
        }
    }

    // MARK: - Hand-over

    fileprivate func attach(_ handOff: HandOff, deliver: @escaping @Sendable (AVAudioPCMBuffer, UInt64) -> Void)
        throws -> AVAudioFormat
    {
        try lock.withLock {
            guard mic != nil, let format else { throw RecorderError.noMicrophone }
            self.handOff?.deliver = nil
            self.handOff = handOff
            handOff.deliver = deliver
            detecting = false
            // In the lock, so no live chunk overtakes the replay.
            for entry in buffer.since(handOff.from) {
                nonisolated(unsafe) let chunk = entry.chunk
                deliver(chunk, entry.end)
            }
            return format
        }
    }

    fileprivate func detach(_ handOff: HandOff) {
        let (wasCurrent, closing): (Bool, (any AudioSource)?) = lock.withLock {
            handOff.deliver = nil
            guard self.handOff === handOff else { return (false, nil) }
            self.handOff = nil
            buffer.clear()
            // Turned off while this dictation recorded: the mic closes now it's done.
            guard wanted else { return (true, closeMic()) }
            return (true, nil)
        }
        closing?.stop()
        guard wasCurrent else { return }
        // Not waited for: this runs as a key dictation ends, on the way to the paste. The
        // detector queue is serial, so a detection already queued finishes (and is ignored,
        // `detecting` is false) before the reset; listening starts again after it.
        queue.async { [self] in
            restDetector()
            lock.withLock { detecting = wanted && mic != nil && self.handOff == nil }
        }
    }
}

/// What `Recorder` records from while the wake word's listener has the mic.
private final class HandOff: AudioSource, @unchecked Sendable {
    // @unchecked: `deliver` is read and written only under the listener's lock.
    let from: UInt64
    /// Strong: the app may let go of the listener mid-dictation (setting turned off), and
    /// the mic must stay until this dictation is done. Released in `stop`.
    let listener: WakeListener
    var deliver: (@Sendable (AVAudioPCMBuffer, UInt64) -> Void)?

    init(listener: WakeListener, from: UInt64) {
        self.listener = listener
        self.from = from
    }

    func start(_ deliver: @escaping @Sendable (AVAudioPCMBuffer, UInt64) -> Void) throws -> AVAudioFormat {
        try listener.attach(self, deliver: deliver)
    }

    func stop() { listener.detach(self) }
}
