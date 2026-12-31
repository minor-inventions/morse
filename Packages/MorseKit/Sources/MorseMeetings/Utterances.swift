import MorseText

/// Cuts a long recording where people pause, so each piece fits a speech model and has a time.
struct Utterances: Sendable {
    struct Piece: Equatable, Sendable {
        /// Sample numbers.
        let range: Range<Int>
    }

    static let rate = 16_000
    static let frame = SpeechSegments.frame
    static let speech = SpeechSegments.speech

    private var segments = SpeechSegments()

    mutating func add(_ level: Float) -> Piece? {
        segments.next(level).map(Piece.init)
    }

    mutating func end() -> Piece? {
        segments.next(nil).map(Piece.init)
    }
}
