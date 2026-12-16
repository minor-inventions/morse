/// Takes fenced code blocks (```) out of a streamed answer: Morse says what code does, it
/// doesn't read it out, save it in history or carry it into a follow-up. A fence cut across
/// two pieces of the stream is held until it's whole. The block's language word goes with it,
/// and so does a block still open when the answer ends. Opening a block ends the sentence
/// before it. Inline `code` stays.
struct CodeFences: Sendable {
    private var inside = false
    /// Backticks read but not yet known to be a fence.
    private var ticks = 0

    /// More of the answer: the part outside code blocks.
    mutating func add(_ chunk: String) -> String {
        var text = ""
        for character in chunk {
            if character == "`" {
                ticks += 1
                if ticks == 3 {
                    ticks = 0
                    if !inside { text.append("\n") }
                    inside.toggle()
                }
                continue
            }
            if ticks > 0, !inside { text += String(repeating: "`", count: ticks) }
            ticks = 0
            if !inside { text.append(character) }
        }
        return text
    }

    /// The answer is over: held backticks outside a block are text.
    mutating func finish() -> String {
        defer {
            ticks = 0
            inside = false
        }
        return inside ? "" : String(repeating: "`", count: ticks)
    }
}
