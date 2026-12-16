import MorseCore

/// When a hands-free question (the assistant's key tapped) is over: after a 2 s pause. The
/// dictation key and the pill end it at once, as they end hands-free; that's the trigger's
/// job, not this.
///
/// Pure and clock-free, like `Trigger`: the app sends how loud each slice of audio was,
/// with its time.
public struct DictationEnd: Sendable {
    public enum Action: Equatable, Sendable {
        /// It's over.
        case finish
    }

    /// The pause that ends a hands-free take. Read speech had 0.2% of its sentences contain a
    /// pause this long or longer (docs/research/wake-word.md); a starting point, for hand test 5.
    public static let pause = 2.0
    /// Nothing said this long after the start: the user changed their mind. Longer than
    /// `pause`, so there's time to start.
    public static let firstWordWithin = 4.0
    /// The first moments don't count as the user starting to talk.
    public static let phraseTail = 0.3

    /// Louder than this is someone talking: `speakingFloor`, or twice the room's own
    /// level before the take, whichever is higher, so a noisy room can still pause.
    public let speaking: Float
    private let started: Double
    private var talked = false
    private var lastLoud: Double

    /// The quietest slice that counts as talking, whatever the room (it's twice the room's
    /// level when that's higher), when the room was measured before the take; with no
    /// measure (after the key), `Audio.quiet`. 0.004: on Savi's mic, last words ("font size",
    /// "branch") come in at 0.005–0.008, and under the old 0.01 (`Audio.quiet`) the pause began
    /// under them. The app's hands-free questions don't measure the room, so they keep
    /// `Audio.quiet`.
    public static let speakingFloor: Float = 0.004

    /// `background`: how loud the room was before the take; 0 when not measured.
    /// `floor`: `speakingFloor`, or another.
    public init(started: Double, background: Float = 0, floor: Float = DictationEnd.speakingFloor) {
        self.started = started
        self.lastLoud = started
        // An unmeasured room (0, after the key) keeps `Audio.quiet`: with no twice-the-room
        // guard, a fan's hum under 0.01 would count as talking and the turn would never end.
        self.speaking = background > 0 ? max(floor, background * 2) : max(Audio.quiet, floor)
    }

    /// How loud the audio up to `time` was (RMS of a slice of about 100 ms).
    public mutating func heard(loudness: Float, at time: Double) -> Action? {
        if loudness >= speaking, time - started >= Self.phraseTail {
            talked = true
            lastLoud = time
            return nil
        }
        guard talked else { return time - started >= Self.firstWordWithin ? .finish : nil }
        return time - lastLoud >= Self.pause ? .finish : nil
    }

    /// When the user last talked, or nil before they did: the start of the wait they feel.
    public var lastSpeech: Double? { talked ? lastLoud : nil }
}
