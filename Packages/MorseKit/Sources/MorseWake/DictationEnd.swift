import MorseCore

/// When a dictation started by the wake word is over (docs/adr/0018-wake-word.md,
/// decision 3): after a 2 s pause, or sooner when "done", said on its own after a
/// short gap, is followed by a shorter pause. The dictation key and the pill end it at once, as they end hands-free;
/// that's the trigger's job, not this.
///
/// Pure and clock-free, like `Trigger`: the app sends how loud each slice of audio was,
/// with its time, and what the last burst of speech said when asked.
public struct DictationEnd: Sendable {
    public enum Action: Equatable, Sendable {
        /// A short pause after a short burst of speech: transcribe the last `seconds` (the
        /// burst, with a margin) and send the text to `said` with this pause's number.
        case check(pause: Int, seconds: Double)
        /// It's over. `SpokenEdges` cuts the "done" only if `said` ended it.
        case finish
    }

    /// The pause that ends a dictation. Read speech had 0.2% of its sentences contain a
    /// pause this long or longer (docs/research/wake-word.md); a starting point, for hand test 5.
    public static let pause = 2.0
    /// The pause after "done" that ends it sooner.
    public static let donePause = 0.7
    /// The gap that makes "done" a word of its own: "Send it to Bob. … Done." ends, "The
    /// build is done" said in one breath doesn't (it waits for the 2 s pause, and keeps "done").
    public static let gapBefore = 0.3
    /// "done" alone is short; a longer burst is a sentence, and isn't checked.
    public static let longestDone = 1.2
    /// Nothing said this long after the phrase: it was a false wake, or the user
    /// changed their mind. Longer than `pause`, so there's time to start.
    public static let firstWordWithin = 4.0
    /// The first moments are the tail of the phrase itself (the recording reaches back
    /// to catch it whole), so they don't count as the user starting to talk.
    public static let phraseTail = 0.3

    /// Louder than this is someone talking: `Audio.quiet`, or twice the room's own
    /// level before the phrase, whichever is higher, so a noisy room can still pause.
    public let speaking: Float
    private let started: Double
    private var talked = false
    private var lastLoud: Double
    /// When the current burst of speech began, after a gap of at least `gapBefore`.
    private var burst: Double
    /// Counts pauses, so an answer about an earlier one is ignored.
    private var pauses = 0
    private var checked = false

    /// `background`: how loud the room was before the phrase (`Wake.background`).
    public init(started: Double, background: Float = 0) {
        self.started = started
        self.lastLoud = started
        self.burst = started
        self.speaking = max(Audio.quiet, background * 2)
    }

    /// How loud the audio up to `time` was (RMS of a slice of about 100 ms).
    public mutating func heard(loudness: Float, at time: Double) -> Action? {
        if loudness >= speaking, time - started >= Self.phraseTail {
            if !talked || time - lastLoud >= Self.gapBefore { burst = time - 0.1 }
            if !talked || checked { pauses += 1 }
            talked = true
            checked = false
            lastLoud = time
            return nil
        }
        guard talked else { return time - started >= Self.firstWordWithin ? .finish : nil }
        let quietFor = time - lastLoud
        if quietFor >= Self.pause { return .finish }
        if quietFor >= Self.donePause, !checked {
            checked = true
            guard lastLoud - burst <= Self.longestDone else { return nil }
            return .check(pause: pauses, seconds: time - burst + 0.2)
        }
        return nil
    }

    /// What the speech model heard in the burst before pause `pause`: `.finish` when it
    /// was "done" and nothing else.
    public func said(_ text: String, pause: Int) -> Action? {
        guard pause == pauses, checked else { return nil }
        let words = text.split(whereSeparator: \.isWhitespace)
        guard words.count == 1, let word = words.first else { return nil }
        return SpokenEdges.bare(String(word)) == SpokenEdges.done ? .finish : nil
    }
}
