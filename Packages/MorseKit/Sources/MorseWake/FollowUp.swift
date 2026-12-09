import MorseCore

/// The follow-up window (docs/adr/0040-a-conversation-keeps-a-few-turns-in-memory-liste.md):
/// for `window` seconds after an answer, speech that starts is the user's next turn, with no
/// wake phrase. Fed the mic's loudness every slice while the window is open; says when speech
/// started, or that the window passed. Speech is loud enough for `long` seconds running, and
/// not much quieter than the user's own last turn: a person across the room or a TV is
/// quieter at the mic than the user. What the words say is checked after (`Closers`).
public struct FollowUp: Sendable, Equatable {
    /// How long the window stays open: Savi's pick, call 1.
    public static let window = 8.0
    /// How long the sound has to last to be speech, as for a woken turn (`DictationEnd`).
    public static let long = 0.3
    /// How much quieter than the user's last turn speech may be: 12 dB, a quarter of the
    /// level. A starting point; hand test 2 tunes it.
    public static let margin: Float = 0.25
    /// How far back from the moment speech was heard the recording starts, so the first
    /// syllable isn't lost (`WakeListener.handOff`).
    public static let reachBack = 0.3

    public enum Action: Sendable, Equatable {
        /// Speech began at this time (`started` of the first loud slice).
        case start(at: Double)
        /// The window passed with no speech.
        case expire
    }

    public let opened: Double
    public let window: Double
    /// The loudness that counts as speech.
    public let speaking: Float
    /// When the current run of loud slices began.
    private var loudSince: Double?

    /// `userLevel`: how loud the user's last turn was at the mic; nil when not known.
    /// `background`: the room's level, as `Wake.background`.
    public init(opened: Double, userLevel: Float? = nil, background: Float = 0, window: Double = FollowUp.window) {
        self.opened = opened
        self.window = window
        speaking = max(Audio.quiet, background * 2, (userLevel ?? 0) * Self.margin)
    }

    /// How loud the user was while talking in a turn: the louder quarter of its 100 ms
    /// slices, so pauses don't pull it down.
    public static func level(of samples: [Float]) -> Float {
        let slice = Audio.sampleRate / 10
        guard samples.count >= slice else { return Audio.loudness(samples) }
        let levels = stride(from: 0, to: samples.count - slice + 1, by: slice)
            .map { Audio.loudness(Array(samples[$0..<$0 + slice])) }.sorted()
        return levels[levels.count * 3 / 4]
    }

    /// One slice of loudness, ending at `time`, `slice` seconds long.
    public mutating func heard(loudness: Float, at time: Double, slice: Double = 0.1) -> Action? {
        if loudness >= speaking {
            let since = loudSince ?? (time - slice)
            loudSince = since
            if time - since >= Self.long - 1e-6 { return .start(at: since) }
            return nil
        }
        loudSince = nil
        return time - opened >= window ? .expire : nil
    }
}
