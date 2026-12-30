import Foundation

/// Fits a dictation to the text just before the cursor: the space it needs, and no capital in the middle of
/// a sentence. After Hex's `continuation.blood` (MIT), but a name keeps its capital: only words that never
/// need one lose it.
public struct CursorJoin: Equatable, Sendable {
    public let prefix: String
    public let body: String

    /// How much of the text before the cursor it needs, in UTF-16 units.
    public static let reach = 64

    public init(after before: String, _ spoken: String) {
        let seen = before.last.map { !$0.isNewline } == true
        let line = before.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).last ?? ""
        let text = line.reversed().drop(while: \.isWhitespace)
        guard seen, let last = text.first else {
            (prefix, body) = ("", spoken)
            return
        }
        let opens = Self.opens(last, before: text.dropFirst().first)
        prefix = opens ? "" : FollowUp.separator(after: before, before: spoken)
        let midSentence = !opens && (last.isLetter || last.isNumber || ",;)]”’\"'".contains(last))
        body = midSentence ? Self.uncapitalized(spoken) : spoken
    }

    /// Straight quotes look the same on both sides. An opening one follows a space or another opening mark.
    private static func opens(_ mark: Character, before: Character?) -> Bool {
        if "([{“‘/@#-_".contains(mark) { return true }
        guard mark == "\"" || mark == "'" else { return false }
        return before.map { $0.isWhitespace || "([{“‘".contains($0) } ?? true
    }

    private static func uncapitalized(_ text: String) -> String {
        let word = text.prefix { $0.isLetter || $0 == "'" || $0 == "’" }
        let lower = word.lowercased()
        // "IT" and "US" aren't "it" and "us".
        guard word.dropFirst() == lower.dropFirst(), let first = word.first, first.isUppercase else { return text }
        let stem = lower.replacing("’", with: "'")
        guard
            ordinary.contains(stem)
                || contractions.contains(where: {
                    stem.hasSuffix($0) && ordinary.contains(String(stem.dropLast($0.count)))
                })
        else { return text }
        return lower + text.dropFirst(word.count)
    }

    private static let contractions = ["'s", "'re", "'ll", "'ve", "'d", "n't"]

    /// Common words a sentence starts with. None is also a name, a month or a product: "will", "may", "mark"
    /// and "I" are left out.
    private static let ordinary = Set(
        """
        a about above across actually add after again against ago all almost already also although always am among
        an and another any anyone anything anyway are around as ask at away back basically be because become been
        before behind being below besides best better between beyond both bring but buy by ca call came can change
        check clearly close come could create currently definitely delete did different do does doing done down
        during each earlier early easily either else email enough especially even eventually ever every everyone
        everything everywhere exactly except explain few finally find first fix for from generally get getting give
        go going good got had hardly has have having he hello help her here hers him his hopefully how however if
        in including instead into is it its just keep know last later least less let like likely look looking lots
        made make making many maybe me meanwhile might mine more moreover most mostly move much must my near nearly
        need neither never next no nobody none nor not nothing now of off often oh ok okay on once one only open or
        other others otherwise our ours out over own people perhaps please possibly probably put quite rather read
        ready really remove run said same say second see seems send several shall she should show similar simply
        since so some somehow someone something sometimes soon start still stop such sure take tell than thank
        thanks that the their theirs them then there therefore these they thing things think this those though
        through throughout to today together tomorrow tonight too toward towards try turn two under unless unlike
        until up update upon us use using usually very wait want was watch we well were what whatever when whenever
        where wherever whether which whichever while who whoever whole whom whose why with within without wo work
        would write yes yesterday yet you your yours
        """.split(whereSeparator: \.isWhitespace).map(String.init))
}
