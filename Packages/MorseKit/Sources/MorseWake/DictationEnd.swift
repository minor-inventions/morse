import MorseCore

/// When a dictation started by the wake word is over (docs/adr/0018-wake-word.md,
/// decision 3): after a 2 s pause, or sooner when the last word before a shorter pause
/// was "done". The dictation key and the pill end it at once, as they end hands-free;
/// that's the trigger's job, not this.
///
/// Pure and clock-free, like `Trigger`: the app sends how loud each slice of audio was,
/// with its time, and what the last word was when asked.
public struct DictationEnd: Sendable {
    public enum Action: Equatable, Sendable {
        /// A short pause: transcribe the last couple of seconds and send `lastWord`
        /// with this pause's number.
        case checkLastWord(pause: Int)
        /// It's over. The text's last word is cut if it's "done" (`SpokenEdges`).
        case finish
    }

    /// The pause that ends a dictation. Read speech had 0.2% of its sentences contain a
    /// pause this long or longer (docs/research/wake-word.md); a starting point, for hand test 5.
    public static let pause = 2.0
    /// The pause after "done" that ends it sooner.
    public static let donePause = 0.7
    /// Nothing said this long after the phrase: it was a false wake, or the user
    /// changed their mind. Longer than `pause`, so there's time to start.
    public static let firstWordWithin = 4.0

    /// Louder than this is someone talking: `Audio.quiet`, or twice the room's own
    /// level before the phrase, whichever is higher, so a noisy room can still pause.
    public let speaking: Float
    private let started: Double
    private var talked = false
    private var lastLoud: Double
    /// Counts pauses, so an answer about an earlier one is ignored.
    private var pauses = 0
    private var checked = false

    /// `background`: how loud the room was before the phrase (`Wake.background`).
    public init(started: Double, background: Float = 0) {
        self.started = started
        self.lastLoud = started
        self.speaking = max(Audio.quiet, background * 2)
    }

    /// How loud the audio up to `time` was (RMS of a slice of about 100 ms).
    public mutating func heard(loudness: Float, at time: Double) -> Action? {
        if loudness >= speaking {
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
            return .checkLastWord(pause: pauses)
        }
        return nil
    }

    /// What the speech model heard as the last word before pause `pause`.
    public func lastWord(_ word: String?, pause: Int) -> Action? {
        guard pause == pauses, checked, let word else { return nil }
        return SpokenEdges.bare(word) == SpokenEdges.done ? .finish : nil
    }

    /// The last word of `text`, for `lastWord`.
    public static func lastWord(of text: String) -> String? {
        text.split(whereSeparator: \.isWhitespace).last.map(String.init)
    }
}
