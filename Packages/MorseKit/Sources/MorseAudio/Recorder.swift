import AVFoundation
import MorseCore
import os

public enum RecorderError: LocalizedError {
    case noMicrophone
    case unsupportedFormat

    public var errorDescription: String? {
        switch self {
        case .noMicrophone: "No microphone found."
        case .unsupportedFormat: "The microphone's audio format isn't supported."
        }
    }
}

/// Records from the default microphone (or another `AudioSource`), converted
/// to 16 kHz mono as it arrives. The mic is open only between `start()` and `stop()`.
public final class Recorder: @unchecked Sendable {
    // @unchecked: `source`, `running` and `ownTake` are only touched under `lock`; what the
    // source's thread writes (`take`) is behind its own lock.
    private let lock = NSLock()
    private var source: (any AudioSource)?
    private var running = false
    private let take = OSAllocatedUnfairLock(initialState: Take())
    private let makeMic: () -> any AudioSource
    /// Host time (`mach_absolute_time`), the clock chunks are stamped with. Tests stop it.
    private let hostTime: @Sendable () -> UInt64
    private let own: OwnSpeech
    private var ownTake: Int?
    /// Made on the first start and kept: tearing down an audio engine takes
    /// about 200 ms, which would land between key release and paste.
    private var mic: (any AudioSource)?
    private let log = Log.make("audio")

    /// The longest `stop()` waits for audio heard before it but not yet
    /// handed over: the mic delivers it in chunks of about 100 ms.
    public static let longestTailWait: Duration = .milliseconds(150)

    private struct Take {
        /// Five ordinary chunks missing from the recording, even after the tail wait.
        static let gap = Audio.gap
        var samples: [Float] = []
        var resampler: Resampler?
        /// Nil until the source has opened, and again after stop.
        var startedAt: UInt64?
        /// Host time just after the last audio delivered.
        var heardUntil: UInt64 = 0
        var hasGap = false
        /// Chunks handed over inside the source's `start`, before the format is known: a
        /// source that replays held audio delivers it there.
        var early = Early()

        mutating func receive(_ chunk: AVAudioPCMBuffer, end: UInt64) {
            guard chunk.frameLength > 0 else { return }
            guard let resampler else { return early.chunks.append((chunk, end)) }
            // Compare the frames' times, not when the callbacks ran. A delayed
            // batch can still cover every word. A real hole survives a reconnect.
            let duration = Double(chunk.frameLength) / chunk.format.sampleRate
            if missingSeconds(at: end) - duration >= Self.gap { hasGap = true }
            samples.append(contentsOf: resampler.convert(chunk))
            heardUntil = max(heardUntil, end)
        }

        func missingSeconds(at time: UInt64) -> Double {
            guard let startedAt else { return 0 }
            let last = heardUntil == 0 ? startedAt : heardUntil
            return time > last ? AVAudioTime.seconds(forHostTime: time - last) : 0
        }
    }

    private struct Early: @unchecked Sendable {
        // @unchecked: AVAudioPCMBuffer isn't Sendable. These are only touched under
        // `take`'s lock, and the source never touches a chunk after handing it over.
        var chunks: [(AVAudioPCMBuffer, UInt64)] = []
    }

    public convenience init(mic: @escaping () -> any AudioSource = { Microphone() }) {
        self.init(mic: mic, hostTime: { mach_absolute_time() })
    }

    init(
        mic: @escaping () -> any AudioSource, hostTime: @escaping @Sendable () -> UInt64, own: OwnSpeech = .shared
    ) {
        self.makeMic = mic
        self.own = own
        self.hostTime = hostTime
    }

    deinit { if let ownTake { own.end(ownTake, at: hostTime()) } }

    /// Marks the user as talking to Morse from now, for a `start` that must follow. The last take can still be
    /// closing, and a meeting writes down what it hears as it hears it.
    public func ask() -> Int { own.begin(at: hostTime()) }

    /// Starts recording from the mic, or from `source` in its place (tests,
    /// and the live test's recorded sentences).
    /// `asked` is what `ask()` returned.
    public func start(from given: (any AudioSource)? = nil, asked: Int? = nil) throws {
        lock.lock()
        defer { lock.unlock() }
        let ownTake = asked ?? own.begin(at: hostTime())
        defer { if self.ownTake != ownTake { own.end(ownTake, at: hostTime()) } }
        guard !running else { return }
        let source: any AudioSource
        if let given {
            source = given
        } else {
            let mic = self.mic ?? makeMic()
            self.mic = mic
            source = mic
        }
        take.withLock { $0 = Take() }
        let take = self.take
        let format = try source.start { chunk, endTime in
            // The source hands each chunk over once and never touches it again.
            nonisolated(unsafe) let chunk = chunk
            take.withLock { $0.receive(chunk, end: endTime) }
        }
        let opened = hostTime()
        guard let resampler = Resampler(from: format) else {
            source.stop()
            throw RecorderError.unsupportedFormat
        }
        // Set after start, under the lock; what came before it is converted now, in order.
        take.withLock { take in
            take.startedAt = opened
            take.resampler = resampler
            for (chunk, endTime) in take.early.chunks {
                take.receive(chunk, end: endTime)
            }
            take.early = Early()
        }
        self.source = source
        self.ownTake = ownTake
        running = true
        log.debug("recording at \(format.sampleRate) Hz, \(format.channelCount) ch")
    }

    /// How loud the last `seconds` were. Hands-free listening uses it to stop
    /// on its own after a long silence.
    public func loudness(lastSeconds seconds: Double = 1) -> Float {
        let count = Int(Double(Audio.sampleRate) * seconds)
        return take.withLock { Audio.loudness(Array($0.samples.suffix(count))) }
    }

    /// A copy of the last `seconds` heard, leaving the take as it is.
    public func recent(seconds: Double) -> [Float] {
        let count = Int(Double(Audio.sampleRate) * seconds)
        return take.withLock { Array($0.samples.suffix(count)) }
    }

    /// How long without frames a recording counts as stalled.
    static let stalledAfter = Audio.stalledAfter

    /// `stalledAfter` without frames. Quiet frames
    /// still advance the clock, even when every sample is exactly zero.
    public var isStalled: Bool {
        take.withLock { [hostTime] in $0.missingSeconds(at: hostTime()) >= Self.stalledAfter }
    }

    /// For callers that only need the samples, including discarding a cancelled take.
    public func stop(trace: Trace? = nil) -> [Float] {
        stopRecording(trace: trace).samples
    }

    /// Stops recording and returns everything heard since `start()`, up to now.
    /// Audio is handed over in chunks, so the last words said before this call
    /// may still be on their way: it waits for them (`longestTailWait` at most),
    /// then flushes the converter, so the end of what was said is never dropped.
    /// `trace` gets the wait as "tail" and closing the mic as "close".
    public func stopRecording(trace: Trace? = nil) -> (samples: [Float], interrupted: Bool) {
        close(trace: trace).heard
    }

    /// The same for a recorder used once: `handOver` gets the recording as soon as the mic is
    /// closed, before the source is freed. Freeing a mic's audio engine is slow, and it still
    /// happens here, on the caller's thread, before this returns.
    public func stopRecording(handOver: ((samples: [Float], interrupted: Bool)) -> Void) {
        let (heard, source) = close(trace: nil)
        withExtendedLifetime(source) { handOver(heard) }
    }

    /// Closes the source and lets go of it: the caller's reference may be the last.
    private func close(trace: Trace?) -> (heard: (samples: [Float], interrupted: Bool), source: (any AudioSource)?) {
        let trace = trace ?? Trace()
        lock.lock()
        defer { lock.unlock() }
        guard running, let source else { return (([], false), nil) }
        let stoppedAt = hostTime()
        if let ownTake { own.end(ownTake, at: stoppedAt) }
        ownTake = nil
        let wait = Self.longestTailWait.components
        let waitSeconds = Double(wait.seconds) + Double(wait.attoseconds) * 1e-18
        let deadline = stoppedAt + AVAudioTime.hostTime(forSeconds: waitSeconds)
        trace.measure("tail") {
            while take.withLock({ $0.heardUntil }) < stoppedAt && hostTime() < deadline {
                usleep(2_000)
            }
        }
        trace.measure("close") { source.stop() }
        self.source = nil
        running = false
        let heard = take.withLock { take in
            let tail = take.resampler?.flush() ?? []
            defer { take = Take() }
            return (take.samples + tail, take.hasGap || take.missingSeconds(at: stoppedAt) >= Take.gap)
        }
        return (heard, source)
    }
}

/// Where recorded audio comes from: the mic, or a file played in real time.
public protocol AudioSource: AnyObject, Sendable {
    /// Starts handing over audio. `deliver` gets each chunk with the host time
    /// (`mach_absolute_time`) just after its last frame. Returns the chunks' format.
    func start(_ deliver: @escaping @Sendable (AVAudioPCMBuffer, UInt64) -> Void) throws -> AVAudioFormat
    /// Stops; nothing is delivered after it returns.
    func stop()
}

/// The default microphone, through AVAudioEngine.
public final class Microphone: AudioSource, @unchecked Sendable {
    // @unchecked: AVAudioEngine isn't Sendable; Recorder calls start and stop
    // one at a time, under its lock.
    private let engine = AVAudioEngine()

    public init() {}

    public func start(_ deliver: @escaping @Sendable (AVAudioPCMBuffer, UInt64) -> Void) throws -> AVAudioFormat {
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw RecorderError.noMicrophone }
        let rate = format.sampleRate
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { chunk, when in
            let start = when.isHostTimeValid ? when.hostTime : mach_absolute_time()
            deliver(chunk, start + AVAudioTime.hostTime(forSeconds: Double(chunk.frameLength) / rate))
        }
        engine.prepare()
        do {
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            throw error
        }
        return format
    }

    public func stop() {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
    }
}

/// Converts chunks in any format to 16 kHz mono as they arrive.
public final class Resampler: @unchecked Sendable {
    // @unchecked: AVAudioConverter isn't Sendable. Recorder only uses it under
    // its take's lock, so one thread at a time.
    private let converter: AVAudioConverter
    private let output: AVAudioFormat
    private let ratio: Double

    /// Picks one channel itself before converting (`Audio.loudestChannel`): converting a
    /// discrete multi-channel mic straight to mono gives silence.
    private let picksChannel: Bool

    public init?(from input: AVAudioFormat) {
        picksChannel = input.channelCount > 1 && input.commonFormat == .pcmFormatFloat32
        let source =
            picksChannel
            ? AVAudioFormat(
                commonFormat: .pcmFormatFloat32, sampleRate: input.sampleRate, channels: 1, interleaved: false)
            : input
        guard
            let source,
            let output = AVAudioFormat(
                commonFormat: .pcmFormatFloat32, sampleRate: Double(Audio.sampleRate), channels: 1,
                interleaved: false),
            let converter = AVAudioConverter(from: source, to: output)
        else { return nil }
        self.converter = converter
        self.output = output
        self.ratio = output.sampleRate / input.sampleRate
    }

    public func convert(_ chunk: AVAudioPCMBuffer) -> [Float] {
        // The converter calls this synchronously, inside `run`, so neither
        // escapes this call (some SDKs mark the block @Sendable).
        nonisolated(unsafe) var given = false
        nonisolated(unsafe) let chunk = picksChannel ? Audio.loudestChannel(chunk) ?? chunk : chunk
        return run(capacity: Double(chunk.frameLength) * ratio) { _, status in
            if given {
                status.pointee = .noDataNow
                return nil
            }
            given = true
            status.pointee = .haveData
            return chunk
        }
    }

    /// What the converter still holds: the last few ms of the take.
    public func flush() -> [Float] {
        var all: [Float] = []
        while true {
            let more = run(capacity: 0) { _, status in
                status.pointee = .endOfStream
                return nil
            }
            if more.isEmpty { return all }
            all += more
        }
    }

    private func run(capacity: Double, _ input: @escaping AVAudioConverterInputBlock) -> [Float] {
        guard let out = AVAudioPCMBuffer(pcmFormat: output, frameCapacity: AVAudioFrameCount(capacity) + 64)
        else { return [] }
        var error: NSError?
        _ = converter.convert(to: out, error: &error, withInputFrom: input)
        guard error == nil, let data = out.floatChannelData else { return [] }
        return Array(UnsafeBufferPointer(start: data[0], count: Int(out.frameLength)))
    }
}
