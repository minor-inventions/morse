import MorseCore

/// Dip first on speakers (ADR 0040, Savi 2026-12-09): with Apple's canceller running, speech
/// over an answer dips Morse, as with headphones, but the canceller leaves some of Morse's
/// voice in the mic. So the gate starts above that leftover echo, and words that are Morse's
/// own sentences heard back don't stop it. A false dip costs a 1.5 s dip, never the answer.
extension BargeIn {
    /// What a dip turned out to be, from its transcript.
    public enum Verdict: String, Sendable, Equatable {
        /// Words for Morse: stop and take them as the next question.
        case question
        /// "Stop", "never mind": stop and wait for a question.
        case closer
        /// "Mm-hmm", or no words: go on.
        case backchannel
        /// Mostly the words Morse is saying, heard back through the speakers: go on.
        case echo
    }

    /// Echo past this share of the transcript's words: they were Morse's.
    public static let echoShare = 0.6
    /// How long the start of an answer is listened to for its leftover echo.
    public static let echoWindow = 1.0

    /// `playing`: the sentences Morse is saying now (the last two).
    public static func verdict(_ text: String, playing: [String]) -> Verdict {
        let words = Closers.words(text)
        if case .backchannel? = Closers.kind(text) { return .backchannel }
        let spoken = Set(playing.suffix(2).flatMap { Closers.words($0) })
        let heardBack = words.filter(spoken.contains).count
        if !words.isEmpty, Double(heardBack) >= Double(words.count) * echoShare { return .echo }
        return Closers.kind(text) == .closer ? .closer : .question
    }

    /// The leftover echo, from the mic's levels in the answer's first `echoWindow`: the median,
    /// so a word the user says then doesn't raise it much.
    public static func echo(_ levels: [Float]) -> Float {
        guard !levels.isEmpty else { return 0 }
        return levels.sorted()[levels.count / 2]
    }
}

/// What barge-in did over a conversation, for one log line at its end: counts only.
public struct BargeInCount: Sendable, Equatable {
    public var dips = 0
    public var stops = 0
    public var closers = 0
    /// Dips that came back up: false dips.
    public var resumes = 0
    public var backchannels = 0
    public var echoes = 0

    public init() {}

    public var summary: String {
        "\(dips) dips, \(stops) stops, \(closers) closers, \(resumes) resumes, \(backchannels) backchannels, \(echoes) echoes"
    }
}
