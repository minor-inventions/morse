import AVFoundation
import MorseCore
import os

/// A mic with Morse's own voice taken out by an on-Mac model
/// (docs/adr/0044-morse-cancels-its-own-echo-with-an-on-mac-model.md, decision 1): each chunk
/// the mic hears is converted to 16 kHz, paired with what Morse played at the same moments
/// (`PlayedReference`), and run through an `EchoCancelling`. What comes out is handed on at
/// 16 kHz mono, with the host time of the mic audio it came from, a few ms later.
///
/// The mic is any `AudioSource`: the plain mic in the app, recorded clips in tests. If the
/// model fails, the rest goes through as the mic heard it and `failure` says why, so the app
/// can go back to another way (ADR 0044, decision 2).
public final class CancelledMic: AudioSource, @unchecked Sendable {
    // @unchecked: `running`, `lastFailure`, `continuation` and `worker` are touched only
    // under `lock`; `queue` runs every delivery, one at a time.
    private let mic: any AudioSource
    private let reference: PlayedReference
    private let canceller: any EchoCancelling
    private let lock = NSLock()
    private let queue = DispatchQueue(label: "fyi.savi.morse.cancelled-mic", qos: .userInteractive)
    private var running = false
    private var lastFailure: String?
    private var continuation: AsyncStream<Piece>.Continuation?
    private var worker: Task<Void, Never>?
    private let log = Log.make("audio")

    /// One mic chunk at 16 kHz, what played over it, and the host time just after it.
    private struct Piece: Sendable {
        let mic: [Float]
        let reference: [Float]
        let end: UInt64
    }

    public init(mic: any AudioSource, reference: PlayedReference, canceller: any EchoCancelling) {
        self.mic = mic
        self.reference = reference
        self.canceller = canceller
    }

    /// Why the model stopped being used, for the log: an error's kind, nothing heard.
    public var failure: String? { lock.withLock { lastFailure } }

    public func start(_ deliver: @escaping @Sendable (AVAudioPCMBuffer, UInt64) -> Void) throws -> AVAudioFormat {
        guard let output = AVAudioFormat(standardFormatWithSampleRate: Double(Audio.sampleRate), channels: 1) else {
            throw RecorderError.unsupportedFormat
        }
        let (pieces, continuation) = AsyncStream<Piece>.makeStream()
        lock.withLock {
            running = true
            lastFailure = nil
            self.continuation = continuation
        }
        let reference = reference
        let converter = Converter()
        do {
            _ = try mic.start { chunk, end in
                let samples = converter.convert(chunk)
                guard !samples.isEmpty else { return }
                continuation.yield(
                    Piece(mic: samples, reference: reference.take(samples.count, endingAt: end), end: end))
            }
        } catch {
            lock.withLock {
                running = false
                self.continuation = nil
            }
            continuation.finish()
            throw error
        }
        let task = Task.detached(priority: .userInitiated) { [weak self] in
            guard let self else { return }
            await self.run(pieces, format: output, deliver: deliver)
        }
        lock.withLock { worker = task }
        return output
    }

    public func stop() {
        mic.stop()
        let (continuation, worker): (AsyncStream<Piece>.Continuation?, Task<Void, Never>?) = lock.withLock {
            running = false
            defer {
                self.continuation = nil
                self.worker = nil
            }
            return (self.continuation, self.worker)
        }
        continuation?.finish()
        worker?.cancel()
        // Wait out a delivery already running, so nothing is delivered after this.
        queue.sync {}
    }

    /// The model's side: one piece at a time, in order.
    private func run(
        _ pieces: AsyncStream<Piece>, format: AVAudioFormat,
        deliver: @escaping @Sendable (AVAudioPCMBuffer, UInt64) -> Void
    ) async {
        let meter = EchoMeter()
        var timeline = Timeline()
        var failed = false
        for await piece in pieces {
            guard !Task.isCancelled else { return }
            timeline.took(piece.mic.count, until: piece.end)
            var out: [Float]
            let began = ContinuousClock.now
            if failed {
                out = piece.mic
            } else {
                do {
                    out = try await canceller.cancel(mic: piece.mic, reference: piece.reference)
                } catch {
                    guard !Task.isCancelled else { return }
                    failed = true
                    let kind = String(describing: type(of: error))
                    lock.withLock { lastFailure = "model failed (\(kind))" }
                    // A kind only.
                    log.error("echo canceller: model failed (\(kind, privacy: .public)), the mic goes through as is")
                    // What the model held back is lost; from here the mic is passed on as heard.
                    timeline.skip(last: piece.mic.count)
                    out = piece.mic
                }
            }
            let took = began.duration(to: .now).components
            let seconds = Double(took.seconds) + Double(took.attoseconds) / 1e18
            if let line = meter.add(mic: piece.mic, reference: piece.reference, out: out, took: seconds) {
                // Levels and a share of the CPU only, for live tests.
                log.info("echo canceller: \(line, privacy: .public)")
            }
            guard !out.isEmpty, let end = timeline.gave(out.count),
                let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(out.count))
            else { continue }
            buffer.frameLength = AVAudioFrameCount(out.count)
            out.withUnsafeBufferPointer { buffer.floatChannelData![0].update(from: $0.baseAddress!, count: out.count) }
            nonisolated(unsafe) let chunk = buffer
            queue.async { [weak self] in
                guard let self, self.lock.withLock({ self.running }) else { return }
                deliver(chunk, end)
            }
        }
    }
}

/// Converts mic chunks to 16 kHz mono, making its converter from the first chunk's format.
/// Only the mic's callback touches it, one chunk at a time.
private final class Converter: @unchecked Sendable {
    // @unchecked: only the mic's callback uses it, and the mic hands over one chunk at a time.
    private var resampler: Resampler?
    private var format: AVAudioFormat?

    func convert(_ chunk: AVAudioPCMBuffer) -> [Float] {
        if format != chunk.format {
            format = chunk.format
            resampler = Resampler(from: chunk.format)
        }
        return resampler?.convert(chunk) ?? []
    }
}

/// Which mic samples the model's output stands for: it comes out sample for sample with
/// what went in, later. Gives each piece of output the host time of the mic audio it matches.
struct Timeline {
    /// Mic samples in so far, and model samples out.
    private(set) var taken = 0
    private(set) var given = 0
    /// For each mic piece: the count of samples in once it was, and the host time after it.
    private var marks: [(count: Int, end: UInt64)] = []

    mutating func took(_ count: Int, until end: UInt64) {
        taken += count
        marks.append((taken, end))
    }

    /// The model dropped what it held, and the last `count` samples in go out as heard:
    /// output lines up with input again from there.
    mutating func skip(last count: Int) {
        given = taken - count
    }

    /// `count` more samples came out: the host time just after the mic audio they match.
    mutating func gave(_ count: Int) -> UInt64? {
        given += count
        marks.removeAll { $0.count < given }
        guard let mark = marks.first else { return nil }
        let early = Double(mark.count - given) / Double(Audio.sampleRate)
        return mark.end - AVAudioTime.hostTime(forSeconds: early)
    }
}
