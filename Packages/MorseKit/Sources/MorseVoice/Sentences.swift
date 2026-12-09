import Foundation

/// Cuts a streamed answer into sentences as it arrives, so the first one can be spoken
/// while the model is still writing the rest
/// (docs/adr/0027-morse-speaks-answers-through-a-replaceable-voice.md).
///
/// A sentence ends at `.`, `!` or `?` followed by a space (closing quotes and brackets
/// go with it), or at a line break. Not at a decimal point ("3.5"), an initial ("U.S."),
/// or a short abbreviation ("e.g.", "Mr."). A sentence that runs on past `longest`
/// characters is cut at its last comma, so the voice never waits on a ramble.
public struct Sentences: Sendable {
    /// Past this many characters with no end in sight, cut at a comma or semicolon.
    public static let longest = 220
    /// …but never leave less than this before the cut.
    static let shortestCut = 60
    static let abbreviations: Set<String> = [
        "mr", "mrs", "ms", "dr", "prof", "st", "vs", "e.g", "i.e", "approx", "inc", "ltd",
    ]

    private var pending = ""

    public init() {}

    /// More of the answer. Returns the sentences it finished, in order.
    public mutating func add(_ text: String) -> [String] {
        pending += text
        var done: [String] = []
        while let end = nextEnd() {
            let sentence = String(pending[..<end]).trimmingCharacters(in: .whitespacesAndNewlines)
            pending = String(pending[end...])
            if !sentence.isEmpty { done.append(sentence) }
        }
        return done
    }

    /// The answer is over: whatever is left, if anything.
    public mutating func finish() -> String? {
        let rest = pending.trimmingCharacters(in: .whitespacesAndNewlines)
        pending = ""
        return rest.isEmpty ? nil : rest
    }

    /// Where the first finished sentence in `pending` ends (exclusive), if one has.
    private func nextEnd() -> String.Index? {
        let text = pending
        var index = text.startIndex
        while index < text.endIndex {
            let character = text[index]
            if character.isNewline { return text.index(after: index) }
            if ".!?".contains(character) {
                var after = text.index(after: index)
                while after < text.endIndex, "\"'”’)]".contains(text[after]) { after = text.index(after: after) }
                // Wait for what follows: "3." might become "3.5".
                guard after < text.endIndex else { break }
                if text[after].isWhitespace, !isAbbreviation(endingAt: index, in: text) { return after }
            }
            index = text.index(after: index)
        }
        return longCut(in: text)
    }

    /// "e.g.", "Mr.", "U.S.": a period that ends a short word rather than a sentence.
    private func isAbbreviation(endingAt period: String.Index, in text: String) -> Bool {
        guard text[period] == "." else { return false }
        let before = text[..<period]
        let word = before.split(whereSeparator: \.isWhitespace).last.map(String.init) ?? ""
        let bare = word.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "(\"'“‘"))
        if Self.abbreviations.contains(bare) { return true }
        // A single letter, or letters with dots between ("U.S"): an initial.
        let letters = bare.split(separator: ".")
        return !letters.isEmpty && letters.allSatisfy { $0.count == 1 && $0.first!.isLetter }
    }

    /// A run-on sentence: cut after its last comma or semicolon, if that leaves enough.
    private func longCut(in text: String) -> String.Index? {
        guard text.count > Self.longest else { return nil }
        let limit = text.index(text.startIndex, offsetBy: Self.longest)
        let head = text[..<limit]
        guard let mark = head.lastIndex(where: { ",;:".contains($0) }),
            text.distance(from: text.startIndex, to: mark) >= Self.shortestCut
        else {
            // No comma: cut at the last space, so the voice keeps going.
            return head.lastIndex(of: " ").map { text.index(after: $0) }
        }
        return text.index(after: mark)
    }
}
