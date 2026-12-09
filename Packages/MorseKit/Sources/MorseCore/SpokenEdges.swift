import Foundation

/// What a dictation started by the wake word cuts off its own text: what's left of the
/// phrase at the start ("…Morse, open the file"), and "done" at the end when the
/// dictation ended on it (docs/adr/0018-wake-word.md, decision 3).
///
/// The clip starts a little before the wake word was heard, so no word said straight
/// after it is lost (`WakeListener.preRoll`); the tail of the phrase that comes with it
/// is cut here, as words, not as audio.
public struct SpokenEdges: Sendable, Equatable {
    /// The wake phrase's words, lowercased: ["hey", "morse"]. Empty cuts nothing at the start.
    public var phrase: [String]
    /// Cut when it's the last word: "done", for a dictation that "done" and a pause ended.
    /// Nil after the key or the pill ended it: the user said "done" on purpose then.
    public var endWord: String?

    public init(phrase: [String] = [], endWord: String? = nil) {
        self.phrase = phrase.map { $0.lowercased() }
        self.endWord = endWord?.lowercased()
    }

    /// The word that ends a hands-free dictation when it's followed by a pause.
    public static let done = "done"

    /// `text` with the edges cut, or exactly as it was when there's nothing to cut.
    public func apply(to text: String) -> String {
        var words = text.split(whereSeparator: \.isWhitespace).map(String.init)

        // The phrase, near the start: the clip begins up to 2 s before it was heard, so a
        // word or two said before it may come first. Everything up to it goes.
        var cutStart = false
        if let through = phraseEnd(in: words) {
            words.removeFirst(through + 1)
            cutStart = true
        }

        var closing: Character?
        var cutEnd = false
        if let endWord, let last = words.last, Self.bare(last) == endWord {
            closing = last.last(where: { ".!?".contains($0) })
            words.removeLast()
            cutEnd = true
        }
        guard cutStart || cutEnd else { return text }

        var result = words.joined(separator: " ")
        if cutStart, let first = result.first, first.isLowercase {
            result = first.uppercased() + result.dropFirst()
        }
        if cutEnd {
            // "Send it to Bob, done." → "Send it to Bob."
            while let last = result.last, ",;:-–—".contains(last) { result.removeLast() }
            let ends = result.last.map { ".!?".contains($0) } ?? true
            if !ends, let closing { result.append(closing) }
        }
        return result
    }

    /// How many words before the phrase may be cut with it.
    static let before = 3

    /// The index of the phrase's last word near the start of `words`, if it's there: the
    /// whole phrase, or its end ("Morse, open…" when only the end was in the clip). Right
    /// after the phrase's other words, its last word may be misheard by a letter or two
    /// ("hey Jovis").
    private func phraseEnd(in words: [String]) -> Int? {
        guard let last = phrase.last else { return nil }
        let bare = words.map(Self.bare)
        let lead = Array(phrase.dropLast())
        for index in bare.indices.prefix(Self.before + phrase.count) {
            let start = index - lead.count
            let follows = start >= 0 && Array(bare[start..<index]) == lead
            if bare[index] == last && (follows || index == 0) { return index }
            if follows, !lead.isEmpty, Self.close(bare[index], last) { return index }
        }
        // Only the end of the phrase was in the clip: its last k words, first.
        for count in stride(from: min(phrase.count, words.count), through: 1, by: -1)
        where Array(bare.prefix(count)) == Array(phrase.suffix(count)) {
            return count - 1
        }
        return nil
    }

    /// Within two edits, for words of four letters or more: "jovis" for "jarvis".
    static func close(_ word: String, _ target: String) -> Bool {
        guard word.count >= 4, target.count >= 4 else { return word == target }
        let a = Array(word), b = Array(target)
        var row = Array(0...b.count)
        for i in 1...a.count {
            var next = [i] + Array(repeating: 0, count: b.count)
            for j in 1...b.count {
                next[j] = min(row[j] + 1, next[j - 1] + 1, row[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1))
            }
            row = next
        }
        return row[b.count] <= 2
    }

    /// Letters and digits only, lowercased: "Morse," → "morse".
    public static func bare(_ word: String) -> String {
        String(word.lowercased().filter { $0.isLetter || $0.isNumber })
    }
}
