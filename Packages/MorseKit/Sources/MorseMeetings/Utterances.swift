import Foundation

/// Cuts a long recording where people pause, so each piece fits a speech model and has a time.
struct Utterances: Sendable {
    struct Piece: Equatable, Sendable {
        /// Sample numbers.
        let range: Range<Int>
    }

    static let rate = 16_000
    static let frame = rate / 10
    /// Loudness (RMS) of speech: quieter is the room.
    static let speech: Float = 0.006
    /// A pause this long ends a piece, in frames.
    var pause = 7
    /// Speech models lose the thread past about half a minute.
    var longest = 240
    /// Kept before and after, so a soft first or last sound isn't cut off.
    var margin = 2

    private var levels: [Float] = []
    private var start: Int?
    private var lastLoud = 0

    init() {}

    /// The next frame's loudness. Returns a piece when one just ended.
    mutating func add(_ level: Float) -> Piece? {
        levels.append(level)
        let now = levels.count - 1
        if level >= Self.speech {
            if start == nil { start = now }
            lastLoud = now
        }
        guard let start else { return nil }
        if now - lastLoud >= pause { return finish(at: lastLoud + 1) }
        guard now - start + 1 >= longest else { return nil }
        // Nobody paused: cut at the quietest moment of the last third.
        let tail = (start + longest * 2 / 3)...now
        let cut = tail.min { levels[$0] < levels[$1] } ?? now
        let piece = piece(from: start, to: cut)
        self.start = cut
        return piece
    }

    mutating func end() -> Piece? {
        start == nil ? nil : finish(at: lastLoud + 1)
    }

    private mutating func finish(at end: Int) -> Piece? {
        defer { start = nil }
        // Only quiet since a cut in the middle of talking.
        guard let start, end > start else { return nil }
        return piece(from: start, to: min(levels.count, end + margin))
    }

    private func piece(from first: Int, to end: Int) -> Piece {
        Piece(range: max(0, first - margin) * Self.frame..<end * Self.frame)
    }
}
