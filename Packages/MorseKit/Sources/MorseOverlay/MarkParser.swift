/// Takes the marks out of a streamed answer as it arrives, so the voice never says them
/// (docs/adr/0028-morse-draws-on-the-screen-in-a-click-through-ove.md). A mark is
/// `[[` … `]]` on one line; one cut across two pieces of the stream is held until it
/// closes. Anything that opens with `[[` and doesn't make a valid mark is dropped, not
/// spoken: an unknown kind, a bad target, no `]]` before a line break or `longest`
/// characters, or the answer ending first. A lone `[` is ordinary text.
public struct MarkParser: Sendable {
    /// What comes out, in the order it was written.
    public enum Piece: Sendable, Equatable {
        case text(String)
        case mark(Mark)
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
    }

    private var state = State.text
    /// Marks read, valid or not: for the logs, as counts.
    public private(set) var dropped = 0

    public init() {}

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
                        state = .text
                        if character.isNewline { plain.append(character) }
                    } else {
                        state = .mark(inside + String(character))
                    }
                case .closing(let inside):
                    if character == "]" {
                        state = .text
                        if let mark = Mark(parsing: inside) {
                            flush()
                            pieces.append(.mark(mark))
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
        case .text: return []
        case .bracket: return [.text("[")]
        case .mark, .closing:
            dropped += 1
            return []
        }
    }
}
