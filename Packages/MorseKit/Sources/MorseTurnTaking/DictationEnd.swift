import MorseCore

/// When a hands-free question (the assistant's key tapped) is over: after a 2 s pause. The
/// dictation key and the pill end it at once, as they end hands-free; that's the trigger's
/// job, not this.
///
/// Pure and clock-free, like `Trigger`: the app sends how loud each slice of audio was,
/// with its time.
public struct DictationEnd: Sendable {
    /// The pause that ends a hands-free take. Read speech had 0.2% of its sentences contain a
    /// pause this long or longer (docs/research/wake-word.md); a starting point, for hand test 5.
    public static let pause = 2.0
    /// Nothing said this long after the start: the user changed their mind. Longer than
    /// `pause`, so there's time to start.
    public static let firstWordWithin = 4.0
    /// The first moments don't count as the user starting to talk.
    public static let phraseTail = 0.3

    /// Louder than this is someone talking (`Audio.quiet`): the room isn't measured after
    /// the key, so a fan's hum under it still counts as a pause and the turn can end.
    public let speaking = Audio.quiet
    private let started: Double
    private var talked = false
    private var lastLoud: Double

    public init(started: Double) {
        self.started = started
        self.lastLoud = started
    }

    /// How loud the audio up to `time` was (RMS of a slice of about 100 ms). True once it's over.
    public mutating func heard(loudness: Float, at time: Double) -> Bool {
        if loudness >= speaking, time - started >= Self.phraseTail {
            talked = true
            lastLoud = time
            return false
        }
        guard talked else { return time - started >= Self.firstWordWithin }
        return time - lastLoud >= Self.pause
    }

    /// When the user last talked, or nil before they did: the start of the wait they feel.
    public var lastSpeech: Double? { talked ? lastLoud : nil }
}
