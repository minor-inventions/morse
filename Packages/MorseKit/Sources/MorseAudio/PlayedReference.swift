import AVFoundation
import MorseCore

/// What Morse's output played, at 16 kHz, placed by host time so the echo canceller can
/// line it up with the mic (docs/adr/0044-morse-cancels-its-own-echo-with-an-on-mac-model.md,
/// decision 3). The mic and the speakers run on their own clocks (a USB mic at 48 kHz, a
/// monitor at 44.1 kHz), so samples are placed by when they were rendered, not counted.
///
/// Fed from a tap on the output's mixer, so it holds what actually went out, a dip included.
/// Asked for the moments a mic chunk covers, it gives back what was rendered then. That is
/// a little ahead of what the mic heard (the output's latency plus the room), which the
/// model absorbs: it held with the reference 50 to 600 ms early in the bench. Only the last
/// `keep` seconds are held, in memory; nothing is written anywhere.
public final class PlayedReference: @unchecked Sendable {
    // @unchecked: everything below is touched only under `lock`.
    private let lock = NSLock()
    /// Seconds held.
    public static let keep = 4.0
    /// A chunk that lands within this of where the last one ended is placed right after it:
    /// host times jitter by a few samples. Further off, the clocks have drifted (or the
    /// output stopped for a while), and the chunk goes where its host time says.
    static let slack = 160
    static let rate = Double(Audio.sampleRate)

    private var samples: [Float] = []
    /// Index (counted at 16 kHz from `anchor`) of `samples[0]`.
    private var first = 0
    /// The host time, in seconds, index 0 stands for.
    private var anchor: Double?

    public init() {}

    /// 16 kHz mono samples the output rendered, starting at host time `start`.
    public func add(_ chunk: [Float], at start: UInt64) {
        guard !chunk.isEmpty else { return }
        let seconds = AVAudioTime.seconds(forHostTime: start)
        lock.withLock {
            let anchor = anchor ?? seconds
            self.anchor = anchor
            let at = Int(((seconds - anchor) * Self.rate).rounded())
            var end = first + samples.count
            if samples.isEmpty {
                first = at
                end = at
            }
            if abs(at - end) > Self.slack {
                if at > end {
                    // A gap: the output was stopped. Silence played then.
                    samples += [Float](repeating: 0, count: at - end)
                } else {
                    // The output's clock ran ahead: what it renders now replaces the overlap.
                    samples.removeLast(min(samples.count, end - at))
                    if samples.isEmpty { first = at }
                }
            }
            samples += chunk
            let extra = samples.count - Int(Self.keep * Self.rate)
            if extra > 0 {
                samples.removeFirst(extra)
                first += extra
            }
        }
    }

    /// What played over the `count` samples that end at host time `end`: zeros where
    /// nothing did.
    public func take(_ count: Int, endingAt end: UInt64) -> [Float] {
        guard count > 0 else { return [] }
        let seconds = AVAudioTime.seconds(forHostTime: end)
        return lock.withLock {
            var out = [Float](repeating: 0, count: count)
            guard let anchor, !samples.isEmpty else { return out }
            let start = Int(((seconds - anchor) * Self.rate).rounded()) - count
            for index in 0..<count {
                let at = start + index - first
                if at >= 0, at < samples.count { out[index] = samples[at] }
            }
            return out
        }
    }

    /// Forgets everything held.
    public func clear() {
        lock.withLock {
            samples = []
            first = 0
            anchor = nil
        }
    }
}
