import Foundation

/// A small deterministic fix to what the speech model wrote, like
/// "localhost 3000" → `localhost:3000`. See docs/adr/0005-text-stages.md.
public struct TextRule: Sendable {
    /// Stable: eval reports, tests and later click-to-fix refer to it.
    public let id: String
    /// Where it runs. Everywhere else the text is left as said.
    public let places: Set<Place>
    /// The edits it makes to a text. Pure: same text in, same edits out.
    public let edits: @Sendable (String) -> [Edit]

    public init(id: String, places: Set<Place> = Place.code, edits: @escaping @Sendable (String) -> [Edit]) {
        self.id = id
        self.places = places
        self.edits = edits
    }
}

/// The rules stage: runs each rule in order on what the spelling stage wrote.
public struct TextRules: Sendable {
    public let rules: [TextRule]

    public init(_ rules: [TextRule]) {
        self.rules = rules
    }

    public static let none = TextRules([])

    /// The source the spelling stage writes as. Rules never edit inside its spans.
    public static let spelling = "words"

    /// The source near misses of real names are written as (`NearMisses` in
    /// MorseCodeWords). Like the spelling stage's, rules never edit inside them.
    public static let nearMiss = "code-near-miss"

    /// Sources whose spans no rule writes inside.
    public static let protected: Set<String> = [spelling, nearMiss]

    /// Runs the rules that apply in `place`, each on the text the one before it left.
    public func apply(to revision: Revision, in place: Place) -> Revision {
        var revision = revision
        for rule in rules where rule.places.contains(place) {
            revision.apply(rule.edits(revision.text), as: rule.id, protecting: Self.protected)
        }
        return revision
    }

    public func apply(_ text: String, in place: Place) -> Revision {
        apply(to: Revision(text), in: place)
    }

    /// Replaces each match of `pattern` with what `transform` returns, or
    /// leaves it if nil. `transform` gets the whole match, then each group
    /// ("" if it didn't take part).
    public static func edits(_ pattern: String, in text: String, _ transform: ([String]) -> String?) -> [Edit] {
        edits(pattern, in: text) { groups, _ in transform(groups) }
    }

    /// `edits`, with `transform` also getting the text before the match, for
    /// rules that look at the word before ("a dash" is the noun).
    public static func edits(_ pattern: String, in text: String, _ transform: ([String], String) -> String?) -> [Edit] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        return edits(regex, in: text, transform)
    }

    /// `edits` with a pattern compiled once, for rules whose pattern is long
    /// enough that compiling it on every dictation shows in the stage's time.
    public static func edits(_ regex: NSRegularExpression, in text: String, _ transform: ([String], String) -> String?)
        -> [Edit]
    {
        let source = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: source.length)).compactMap { match in
            let groups = (0..<match.numberOfRanges).map { index in
                let range = match.range(at: index)
                return range.location == NSNotFound ? "" : source.substring(with: range)
            }
            let before = source.substring(to: match.range.location)
            guard let replacement = transform(groups, before), let range = Range(match.range) else { return nil }
            return Edit(range: range, replacement: replacement)
        }
    }

    /// The last word of `text`, as written ("" if none).
    static func lastWord(_ text: String) -> String {
        String(text.reversed().drop(while: { $0 == " " }).prefix(while: { !$0.isWhitespace }).reversed())
    }
}
