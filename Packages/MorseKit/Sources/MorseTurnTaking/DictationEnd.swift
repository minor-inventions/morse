import MorseCore

/// When a hands-free question (the assistant's key tapped) is over: after a 2 s pause, or sooner when
/// "done", said on its own after a short gap, is followed by a shorter pause. With `judging`
/// on (a question for the assistant), each pause is also put to an end-of-turn model after
/// `judgeAfter`: when it hears a finished sentence, the turn ends at `quickPause`; when it
/// doesn't ("and um…"), the 2 s rule stands. The dictation key and the pill end it at once,
/// as they end hands-free; that's the trigger's job, not this. The app acts only on `judge` and
/// `finish`: it ignores "done" (`check`) and `peek`, since the look starts at the key.
///
/// Pure and clock-free, like `Trigger`: the app sends how loud each slice of audio was,
/// with its time, and what the last burst of speech said when asked.
public struct DictationEnd: Sendable {
    public enum Action: Equatable, Sendable {
        /// A short pause after a short burst of speech: transcribe the last `seconds` (the
        /// burst, with a margin) and send the text to `said` with this pause's number.
        case check(pause: Int, seconds: Double)
        /// A short pause: ask the end-of-turn model whether the last `seconds` of audio end
        /// a finished turn, and send its answer to `judged` with this pause's number.
        case judge(pause: Int, seconds: Double)
        /// The user has talked for `peekAfter`: enough to transcribe what's there and know
        /// whether it's a question, so the assistant can start looking. Once per dictation,
        /// and only with `judging` on.
        case peek
        /// It's over.
        case finish
    }

    /// The pause that ends a hands-free take. Read speech had 0.2% of its sentences contain a
    /// pause this long or longer (docs/research/wake-word.md); a starting point, for hand test 5.
    public static let pause = 2.0
    /// The pause after "done" that ends it sooner.
    public static let donePause = 0.7
    /// The gap that makes "done" a word of its own: "Send it to Bob. … Done." ends, "The
    /// build is done" said in one breath doesn't (it waits for the 2 s pause, and keeps "done").
    public static let gapBefore = 0.3
    /// "done" alone is short; a longer burst is a sentence, and isn't checked.
    public static let longestDone = 1.2
    /// Nothing said this long after the start: the user changed their mind. Longer than
    /// `pause`, so there's time to start.
    public static let firstWordWithin = 4.0
    /// With `judging`: how long a pause lasts before the end-of-turn model is asked. Long
    /// enough to be more than the gap between words, short enough that its answer is back
    /// before `quickPause`.
    public static let judgeAfter = 0.2
    /// With `judging`: the pause that ends a turn the model heard as finished.
    /// 0.6 s: at 0.5 s, 68 of 300 read passages ended at an inner pause; at 0.6 s, 43
    /// (research/turn-taking).
    public static let quickPause = 0.6
    /// Times are sums of 100 ms slices: 0.6 can come out as 0.5999…, a slice late.
    static let slack = 1e-6
    /// How much audio the end-of-turn model hears: Smart Turn's window.
    public static let judgeWindow = 8.0
    /// How long the user talks before the first `peek`.
    public static let peekAfter = 1.0
    /// The first moments don't count as the user starting to talk.
    public static let phraseTail = 0.3

    /// Louder than this is someone talking: `speakingFloor`, or twice the room's own
    /// level before the take, whichever is higher, so a noisy room can still pause.
    public let speaking: Float
    private let started: Double
    private var talked = false
    private var lastLoud: Double
    /// When the current burst of speech began, after a gap of at least `gapBefore`.
    private var burst: Double
    /// Counts pauses, so an answer about an earlier one is ignored.
    private var pauses = 0
    private var checked = false
    /// Put pauses to the end-of-turn model.
    public let judging: Bool
    /// The pause that ends a finished turn: `quickPause`, or another for the research bench.
    public let finishedPause: Double
    private var judgeAsked = false
    /// The model heard this pause's speech as a finished turn.
    private var complete = false
    private var firstLoud: Double?
    private var peeked = false
    /// What ended it, once it's over: for the turn's timing line (`TurnTimeline`).
    public private(set) var ending: TurnTimeline.Ending?

    /// The quietest slice that counts as talking, whatever the room (it's twice the room's
    /// level when that's higher), when the room was measured before the take; with no
    /// measure (after the key), `Audio.quiet`. 0.004: on Savi's mic, last words ("font size", "branch")
    /// come in at 0.005–0.008, and under the old 0.01 (`Audio.quiet`) the pause began under
    /// them, so a turn heard as finished lost them: 5 of 29 of his finished questions. At
    /// 0.004, none (research/turn-taking `mine`). Only a measured room uses it, and the app
    /// measured the room only before the wake phrase: since the wake word went (2026-12-16),
    /// the app's hands-free questions keep `Audio.quiet`.
    public static let speakingFloor: Float = 0.004

    /// `background`: how loud the room was before the take; 0 when not measured.
    /// `judging`: ask the end-of-turn model at each pause (`judge`, `judged`).
    /// `floor`: `speakingFloor`, or another for the research bench.
    public init(
        started: Double, background: Float = 0, judging: Bool = false, finishedPause: Double = DictationEnd.quickPause,
        floor: Float = DictationEnd.speakingFloor
    ) {
        self.judging = judging
        self.finishedPause = max(finishedPause, Self.judgeAfter)
        self.started = started
        self.lastLoud = started
        self.burst = started
        // An unmeasured room (0, after the key) keeps `Audio.quiet`: with no twice-the-room
        // guard, a fan's hum under 0.01 would count as talking and the turn would never end.
        self.speaking = background > 0 ? max(floor, background * 2) : max(Audio.quiet, floor)
    }

    /// How loud the audio up to `time` was (RMS of a slice of about 100 ms).
    public mutating func heard(loudness: Float, at time: Double) -> Action? {
        if loudness >= speaking, time - started >= Self.phraseTail {
            if !talked || time - lastLoud >= Self.gapBefore { burst = time - 0.1 }
            if !talked || checked || judgeAsked { pauses += 1 }
            talked = true
            checked = false
            judgeAsked = false
            complete = false
            lastLoud = time
            if firstLoud == nil { firstLoud = time }
            if judging, !peeked, let firstLoud, time - firstLoud + Self.slack >= Self.peekAfter {
                peeked = true
                return .peek
            }
            return nil
        }
        guard talked else { return time - started >= Self.firstWordWithin ? .finish : nil }
        let quietFor = time - lastLoud
        if quietFor >= Self.pause { return finish(.pause) }
        if complete, quietFor + Self.slack >= finishedPause { return finish(.heardFinished) }
        if judging, !judgeAsked, quietFor + Self.slack >= Self.judgeAfter {
            judgeAsked = true
            return .judge(pause: pauses, seconds: Self.judgeWindow)
        }
        if quietFor >= Self.donePause, !checked {
            checked = true
            guard lastLoud - burst <= Self.longestDone else { return nil }
            return .check(pause: pauses, seconds: time - burst + 0.2)
        }
        return nil
    }

    /// The number of the pause under way (or the next one, while the user talks): an answer
    /// or a transcript made in pause `pause` still holds while this hasn't moved on.
    public var pause: Int { pauses }

    /// When the user last talked, or nil before they did: the start of the wait they feel.
    public var lastSpeech: Double? { talked ? lastLoud : nil }

    /// The end-of-turn model's answer about pause `pause`, as of `time`: `.finish` when it
    /// heard a finished turn and the pause has already reached `finishedPause`; otherwise the
    /// turn ends at `finishedPause` (from `heard`) if it was finished, or on the 2 s rule.
    /// An answer about an earlier pause is ignored.
    public mutating func judged(complete: Bool, pause: Int, at time: Double) -> Action? {
        guard judging, pause == pauses, judgeAsked, complete else { return nil }
        self.complete = true
        return time - lastLoud + Self.slack >= finishedPause ? finish(.heardFinished) : nil
    }

    private mutating func finish(_ ending: TurnTimeline.Ending) -> Action {
        self.ending = ending
        return .finish
    }

    /// What the speech model heard in the burst before pause `pause`: `.finish` when it
    /// was "done" and nothing else.
    public func said(_ text: String, pause: Int) -> Action? {
        guard pause == pauses, checked else { return nil }
        let words = text.split(whereSeparator: \.isWhitespace)
        guard words.count == 1, let word = words.first else { return nil }
        return SpokenWord.bare(String(word)) == SpokenWord.done ? .finish : nil
    }
}
