import Foundation

/// Fits a dictation to the text just before the cursor: the space it needs, and no capital in the middle of
/// a sentence. After Hex's `continuation.blood` (MIT), but a name keeps its capital: only words that never
/// need one lose it. Where it can't tell, the dictation goes in as it is.
public struct CursorJoin: Equatable, Sendable {
    public let prefix: String
    public let body: String

    /// How much of the text before the cursor it needs, in UTF-16 units.
    public static let reach = 64

    /// `space` is what's already known to belong between the two, after the user's own last dictation.
    public init(after before: String, _ spoken: String, space: String = "") {
        // Some editors keep invisible characters in an empty line.
        let before = String(String.UnicodeScalarView(before.unicodeScalars.filter { !Self.invisible.contains($0) }))
        let line = before.last?.isNewline == false ? before.split(whereSeparator: \.isNewline).last ?? "" : ""
        let text = line.reversed().drop(while: \.isWhitespace)
        guard let last = text.first else {
            (prefix, body) = (space, spoken)
            return
        }
        let closes = Self.closes(last, before: text.dropFirst().first)
        // Before one small word these can be inside code or an address: "self." and "http:". The speech model
        // starts some sentences small too, but those have more words.
        let word = spoken.first?.isLowercase == true && !spoken.contains(where: \.isWhitespace)
        let ends = ".:!?".contains(last) && !word && !line.hasAddressAtEnd
        let takesSpace = last.isLetter || last.isNumber || closes || ends || ",;…%".contains(last) || last.isEmoji
        prefix = space.isEmpty && takesSpace ? FollowUp.separator(after: before, before: spoken) : space
        // A sentence can end inside its quotes or brackets.
        let said = text.drop { ")]}\"'”’»".contains($0) }.first
        let goesOn =
            (closes || last.isLetter || last.isNumber || ",;".contains(last))
            && said.map { $0.isLetter || $0.isNumber || ",;".contains($0) } == true && !Self.isListMarker(line)
        body = goesOn ? Self.uncapitalized(spoken) : spoken
    }

    private static let invisible: Set<Unicode.Scalar> = ["\u{200B}", "\u{2060}", "\u{FEFF}"]

    /// Straight quotes look the same on both sides. A closing one follows a word or its punctuation.
    private static func closes(_ mark: Character, before: Character?) -> Bool {
        if ")]}”’»".contains(mark) { return true }
        guard mark == "\"" || mark == "'", let before else { return false }
        return before.isLetter || before.isNumber || ".,!?…)]}”’".contains(before)
    }

    /// "1)", "b)" and "- [ ]" start a line of their own.
    private static func isListMarker(_ line: Substring) -> Bool {
        line.split(whereSeparator: \.isWhitespace).allSatisfy { piece in
            ["-", "*", "+", "•", ">", "[", "]", "[]", "[x]", "[X]"].contains(piece)
                || piece.last == ")" && piece.count <= 4
                    && (piece.dropLast().allSatisfy(\.isNumber) || piece.dropLast().drop { $0 == "(" }.count == 1)
        }
    }

    private static func uncapitalized(_ text: String) -> String {
        let word = text.prefix { $0.isLetter || $0 == "'" || $0 == "’" }
        let rest = text.dropFirst(word.count)
        let lower = word.lowercased()
        // "IT" and "US" aren't "it" and "us".
        guard word.dropFirst() == lower.dropFirst(), let first = word.first, first.isUppercase else { return text }
        // "Next.js" and "A/B" are names.
        guard rest.drop(while: { ".,;:!?…".contains($0) }).first?.isWhitespace != false else { return text }
        // So are "Best Buy" and "The Great Gatsby", and "Plan A" may be.
        let next = rest.drop { !$0.isLetter && !$0.isNumber }.prefix { $0.isLetter || $0 == "'" || $0 == "’" }
        if lower == "a" || lower == "an", next.isEmpty { return text }
        let isI = next == "I" || next.hasPrefix("I'") || next.hasPrefix("I’")
        guard next.first?.isUppercase != true || isI || joining.contains(lower) else { return text }
        let stem = lower.replacing("’", with: "'")
        guard
            ordinary.contains(stem)
                || contractions.contains(where: {
                    stem.hasSuffix($0) && ordinary.contains(String(stem.dropLast($0.count)))
                })
        else { return text }
        return lower + rest
    }

    /// Before a name these are still just words: "And Sarah".
    private static let joining: Set = ["and", "because", "but", "if", "or"]

    private static let contractions = ["'s", "'re", "'ll", "'ve", "'d", "n't"]

    /// Common words a sentence starts with. None is also a name, a month or a product: "will", "may", "go", "keep"
    /// and "I" are left out.
    private static let ordinary = Set(
        """
        a about above across actually add after again against ago all almost already also although always am among
        an and another any anyone anything anyway are around as ask at away back basically be because become been
        before behind being below besides best better between beyond both bring but buy by ca call came can change
        check clearly close come could create currently definitely delete did different do does doing done down
        during each earlier early easily either else email enough especially even eventually ever every everyone
        everything everywhere exactly except explain few finally find first fix for from generally get getting give
        going good got had hardly has have having he hello help her here hers him his hopefully how however if
        in including instead into is it its just know last later least less let like likely look looking lots
        made making many maybe me meanwhile might mine more moreover most mostly move much must my near nearly
        need neither never no nobody none nor not nothing now of off often oh ok okay on once one only open or
        other others otherwise our ours out over own people perhaps please possibly probably put quite rather read
        ready really remove run said same say second see seems send several shall she should show similar simply
        since so some somehow someone something sometimes soon start still stop such sure take tell than thank
        thanks that the their theirs them then there therefore these they thing think this those though
        through throughout to today tomorrow tonight too toward towards try turn two under unless unlike
        until up update upon us use using usually very wait want was watch we well were what whatever when whenever
        where wherever whether which whichever while who whoever whole whom whose why with within without wo work
        would write yes yesterday yet you your yours
        """.split(whereSeparator: \.isWhitespace).map(String.init))
}

extension Character {
    fileprivate var isEmoji: Bool {
        unicodeScalars.contains { $0.properties.isEmojiPresentation || $0 == "\u{FE0F}" }
    }
}

extension Substring {
    /// "https://example." or "name@example.": what follows may belong to it.
    fileprivate var hasAddressAtEnd: Bool {
        let word = split(omittingEmptySubsequences: false, whereSeparator: \.isWhitespace).last ?? ""
        return word.contains("://") || word.contains("@") || word.hasPrefix("www.")
    }
}
