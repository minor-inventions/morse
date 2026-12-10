import MorseCore

/// When a recorded question stops by itself (`just record-evals`): after the last word
/// and `quietAfter` of quiet, so the clip keeps the real pause and room after the
/// question, which `turn-bench mine` replays. Pressing a key to stop would cut that pause
/// short and put the key's click in it. Fed one 100 ms slice's loudness at a time. Pure.
public struct TakeEnd: Sendable {
    /// Quiet after the last word before the take stops: longer than the assistant's
    /// 2 s fallback pause, so every ending the bench tries fits inside the clip.
    public static let quietAfter = 2.5
    /// Nobody talking this long from the start: stop, nothing was said.
    public static let nothingSaid = 6.0
    /// No take runs longer than this.
    public static let longest = 20.0

    /// The quietest slice so far: the room's own level. People breathe between words, so
    /// there's always a quiet slice to find it in.
    private var roomLevel: Float = .infinity
    private var lastLoud: Double?

    public init() {}

    /// Stopped at `longest` while still talking: the end of what was said is missing.
    public private(set) var ranOut = false

    /// Whether anything louder than the room was heard.
    public var heardSpeech: Bool { lastLoud != nil }

    /// Louder than this is someone talking: `Audio.quiet`, or twice the room's level.
    var speaking: Float { max(Audio.quiet, roomLevel.isFinite ? roomLevel * 2 : 0) }

    /// One slice heard, ending at `time` seconds into the take. True when the take is over.
    public mutating func heard(loudness: Float, at time: Double) -> Bool {
        let slack = 1e-6
        // Zero is an empty slice (no audio arrived yet), not a silent room.
        if loudness > 0 { roomLevel = min(roomLevel, loudness) }
        if loudness >= speaking { lastLoud = time }
        if time >= Self.longest - slack {
            ranOut = lastLoud.map { time - $0 < Self.quietAfter } ?? false
            return true
        }
        guard let lastLoud else { return time >= Self.nothingSaid - slack }
        return time - lastLoud >= Self.quietAfter - slack
    }
}
