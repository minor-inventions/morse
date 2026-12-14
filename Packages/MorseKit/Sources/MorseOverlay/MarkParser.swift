/// Takes the marks out of a streamed answer as it arrives, so the voice never says them
/// (docs/adr/0028-morse-draws-on-the-screen-in-a-click-through-ove.md). A mark is
/// `[[` … `]]` on one line; one cut across two pieces of the stream is held until it
/// closes. Anything that opens with `[[` and doesn't make a valid mark is dropped, not
/// spoken: an unknown kind, a bad target, or the answer ending first. One that breaks a
/// line or runs past `longest` characters is thrown away up to its `]]` (at most
/// `longestSkip` characters). A lone `[` is ordinary text. Board tags (`[[node a "Tokens"]]`,
/// ADR 0036) ride the same way and come out as `.visual`.
public struct MarkParser: Sendable {
    /// What comes out, in the order it was written.
    public enum Piece: Sendable, Equatable {
        case text(String)
        case mark(Mark)
        /// A tag for the board (`Visual`).
        case visual(Visual.Tag)
        case cue(GuidanceCue)
    }

    /// The longest a mark's inside may be before it's treated as broken.
    public static let longest = 160

    private enum State: Sendable {
        case text
        /// One `[`: maybe a mark, maybe text.
        case bracket
        /// Inside `[[`; the string is what's been read so far.
        case mark(String)
        /// Inside, and one `]` read.
        case closing(String)
        /// A broken mark: everything up to its `]]` is thrown away, so no tail of it is
        /// spoken. `count` characters so far; `bracket`: the last one was `]`.
        case skipping(count: Int, bracket: Bool)
    }

    /// The most a broken mark may swallow before what follows counts as text again, so a
    /// stray `[[` can't silence the rest of an answer.
    public static let longestSkip = 400

    private var state = State.text
    /// Marks read, valid or not: for the logs, as counts.
    public private(set) var dropped = 0

    /// Reads a tag's inside into a mark or a board tag, or nil when it's neither. The assistant
    /// passes its registered show capabilities' readers (`ShowCapabilities.read`, ADR 0038).
    private let read: @Sendable (String) -> Piece?

    /// `read`: by default marks, then board and canvas tags.
    public init(read: @escaping @Sendable (String) -> Piece? = MarkParser.marksAndTags) {
        self.read = read
    }

    /// A mark, else a board or canvas tag.
    @Sendable public static func marksAndTags(_ inside: String) -> Piece? {
        if let mark = Mark(parsing: inside) { return .mark(mark) }
        if let cue = GuidanceCue(rawValue: inside) { return .cue(cue) }
        return Visual.Tag(parsing: inside).map(Piece.visual)
    }

    /// More of the answer. Returns the text that's safe to speak and the marks, in order.
    public mutating func add(_ chunk: String) -> [Piece] {
        var pieces: [Piece] = []
        var plain = ""
        func flush() {
            if !plain.isEmpty { pieces.append(.text(plain)) }
            plain = ""
        }
        for character in chunk {
            var again = true
            while again {
                again = false
                switch state {
                case .text:
                    if character == "[" { state = .bracket } else { plain.append(character) }
                case .bracket:
                    if character == "[" {
                        state = .mark("")
                    } else {
                        plain.append("[")
                        state = .text
                        again = true
                    }
                case .mark(let inside):
                    if character == "]" {
                        state = .closing(inside)
                    } else if character.isNewline || inside.count >= Self.longest {
                        dropped += 1
                        state = .skipping(count: inside.count + 1, bracket: false)
                    } else {
                        state = .mark(inside + String(character))
                    }
                case .skipping(let count, let bracket):
                    if bracket, character == "]" {
                        state = .text
                    } else if count >= Self.longestSkip {
                        state = .text
                        again = true
                    } else {
                        state = .skipping(count: count + 1, bracket: character == "]")
                    }
                case .closing(let inside):
                    if character == "]" {
                        state = .text
                        if let piece = read(inside) {
                            flush()
                            pieces.append(piece)
                        } else {
                            dropped += 1
                        }
                    } else {
                        state = .mark(inside + "]")
                        again = true
                    }
                }
            }
        }
        flush()
        return pieces
    }

    /// The answer is over: a held `[` is text; an unfinished mark is dropped.
    public mutating func finish() -> [Piece] {
        defer { state = .text }
        switch state {
        case .text, .skipping: return []
        case .bracket: return [.text("[")]
        case .mark, .closing:
            dropped += 1
            return []
        }
    }
}
