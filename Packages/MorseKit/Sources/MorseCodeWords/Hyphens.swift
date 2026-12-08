import Foundation
import MorseCore

/// A said "dash" between two words joins them: "content dash type" →
/// `content-type`, "cherry dash pick" → `cherry-pick`. Before "header", each
/// part gets a capital: `Content-Type header`. Flags ("dash dash force", "dash
/// m") are the rules stage's; this leaves single letters to it. Not after a
/// word that makes it the noun or the verb: "a dash of salt", "had to dash".
enum Hyphens {
    /// Words with "dash" between them, and whether "header" comes next.
    private static let pattern = try! NSRegularExpression(  // A fixed pattern; CodeWordsTests run it.
        pattern:
            #"(?<![A-Za-z0-9_-])([A-Za-z][A-Za-z0-9]*)((?: [Dd]ash [A-Za-z][A-Za-z0-9]*)+)(?![A-Za-z0-9_])(?=( [Hh]eaders?\b)?)"#
    )

    static func edits(_ text: String) -> [Edit] {
        TextRules.edits(pattern, in: text) { match, _ in
            let parts =
                [match[1]] + match[2].split(separator: " ").map(String.init).filter { $0.lowercased() != "dash" }
            // Both sides name-like, and more than a letter after (a short flag otherwise).
            guard parts.allSatisfy({ !notJoined.contains($0.lowercased()) }),
                parts.dropFirst().allSatisfy({ $0.count > 1 })
            else { return nil }
            let header = !match[3].isEmpty
            let written = parts.map { header ? Files.capitalized($0.lowercased()) : $0 }.joined(separator: "-")
            return written == match[0] ? nil : written
        }
    }

    /// Words either side of "dash" that make it English.
    static let notJoined: Set<String> = Vocabulary.function.union([
        "mad", "quick", "little", "made", "make", "em", "en", "final", "last", "had", "have", "has", "plan",
        "off", "away", "across", "back", "home", "over", "out", "dash", "dashed", "dashes",
    ])
}
