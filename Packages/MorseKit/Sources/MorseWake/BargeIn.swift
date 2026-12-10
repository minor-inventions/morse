import MorseCore

/// Cutting in on an answer by voice (docs/adr/0040-a-conversation-keeps-a-few-turns-in-memory-liste.md,
/// decision 6, call 2): only with headphones, where the mic doesn't hear Morse. Fed the mic's
/// loudness every slice while Morse plays. Speech for `long` seconds ducks the voice; once
/// there's `judgeAfter` seconds of it, what was said is transcribed and judged (words that
/// aren't only "mm-hmm" stop the answer, `Closers`); quiet for `resumeAfter` seconds and the
/// voice comes back up and goes on, as LiveKit does with a false interruption.
public struct BargeIn: Sendable, Equatable {
    public static let long = 0.3
    public static let judgeAfter = 0.6
    public static let resumeAfter = 1.5

    public enum Action: Sendable, Equatable {
        /// Someone's talking: lower the voice. `since`: when it began.
        case duck(since: Double)
        /// Enough to tell what it is: transcribe what was said since then and decide.
        case judge(since: Double)
        /// It was nothing: the voice back up.
        case resume
    }

    public let speaking: Float
    private var loudSince: Double?
    private var ducked: Duck?

    private struct Duck: Sendable, Equatable {
        var since: Double
        var lastLoud: Double
        var judged = false
    }

    /// `background`, `userLevel`: as `FollowUp` has them. `floor`: the quietest that counts
    /// as speech in a silent room.
    public init(background: Float = 0, userLevel: Float? = nil, floor: Float = Audio.quiet) {
        speaking = max(floor, background * 2, (userLevel ?? 0) * FollowUp.margin)
    }

    public var isDucked: Bool { ducked != nil }

    public mutating func heard(loudness: Float, at time: Double, slice: Double = 0.05) -> Action? {
        let loud = loudness >= speaking
        if var duck = ducked {
            if loud { duck.lastLoud = time }
            if !duck.judged, time - duck.since >= Self.judgeAfter - 1e-6 {
                duck.judged = true
                ducked = duck
                return .judge(since: duck.since)
            }
            if !loud, time - duck.lastLoud >= Self.resumeAfter - 1e-6 {
                ducked = nil
                loudSince = nil
                return .resume
            }
            ducked = duck
            return nil
        }
        guard loud else {
            loudSince = nil
            return nil
        }
        let since = loudSince ?? (time - slice)
        loudSince = since
        guard time - since >= Self.long - 1e-6 else { return nil }
        ducked = Duck(since: since, lastLoud: time)
        return .duck(since: since)
    }
}
