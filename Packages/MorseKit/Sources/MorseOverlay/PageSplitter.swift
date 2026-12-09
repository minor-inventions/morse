/// Takes code blocks out of a streamed answer as it arrives: what's inside a ``` fence is the
/// canvas's page (ADR 0036), never spoken. A fence cut across two pieces of the stream is held
/// until it's whole. The fence's language word (`html`, `svg`) is dropped; so is a block left
/// open when the answer ends, after what it held went to the page. Opening a block ends the
/// sentence before it, with a line break.
public struct PageSplitter: Sendable {
    public enum Piece: Sendable, Equatable {
        /// To speak (marks and tags still in it).
        case text(String)
        /// Part of the page.
        case page(String)
    }

    private var inside = false
    /// Backticks read but not yet known to be a fence.
    private var ticks = 0
    /// Inside, right after the opening fence: the language word, to skip.
    private var skippingWord = false

    public init() {}

    public mutating func add(_ chunk: String) -> [Piece] {
        var pieces: [Piece] = []
        var current = ""
        func flush() {
            guard !current.isEmpty else { return }
            pieces.append(inside ? .page(current) : .text(current))
            current = ""
        }
        for character in chunk {
            if skippingWord {
                if character.isNewline { skippingWord = false }
                if !character.isLetter, !character.isNewline, !character.isWhitespace {
                    // No language word: this is the page already.
                    skippingWord = false
                    current.append(character)
                }
                continue
            }
            if character == "`" {
                ticks += 1
                if ticks == 3 {
                    ticks = 0
                    flush()
                    // A page ends the sentence before it, so the intro is spoken while the
                    // page is written.
                    if !inside { pieces.append(.text("\n")) }
                    inside.toggle()
                    skippingWord = inside
                }
                continue
            }
            if ticks > 0 {
                current += String(repeating: "`", count: ticks)
                ticks = 0
            }
            current.append(character)
        }
        flush()
        return pieces
    }

    /// The answer is over: held backticks are text; an open block simply ends.
    public mutating func finish() -> [Piece] {
        defer {
            ticks = 0
            inside = false
            skippingWord = false
        }
        guard ticks > 0 else { return [] }
        let held = String(repeating: "`", count: ticks)
        return [inside ? .page(held) : .text(held)]
    }
}
