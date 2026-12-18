import Foundation
import MorseSpeech

/// HTTP header names said with "dash": "the content dash type header" →
/// `the Content-Type header`. Only before "header": anywhere else "door dash
/// tonight", "a hundred meter dash" and "a dash cam" are English. Flags ("dash
/// dash force", "dash m") are the rules stage's.
enum Hyphens {
    /// Words with "dash" between them, then "header".
    private static let pattern = try! NSRegularExpression(  // A fixed pattern; CodeWordsTests run it.
        pattern:
            #"(?<![A-Za-z0-9_-])([A-Za-z][A-Za-z0-9]*)((?: [Dd]ash [A-Za-z][A-Za-z0-9]*)+)(?= [Hh]eaders?\b)"#
    )

    static func edits(_ text: String) -> [Edit] {
        TextRules.edits(pattern, in: text) { match, _ in
            let parts =
                [match[1]] + match[2].split(separator: " ").map(String.init).filter { $0.lowercased() != "dash" }
            // Both sides name-like, and more than a letter after (a short flag otherwise).
            guard parts.allSatisfy({ !notJoined.contains($0.lowercased()) }),
                parts.dropFirst().allSatisfy({ $0.count > 1 })
            else { return nil }
            let written = parts.map { Files.capitalized($0.lowercased()) }.joined(separator: "-")
            return written == match[0] ? nil : written
        }
    }

    /// Words either side of "dash" that make it English.
    static let notJoined: Set<String> = Vocabulary.function.union([
        "mad", "quick", "little", "made", "make", "em", "en", "final", "last", "had", "have", "has", "plan",
        "off", "away", "across", "back", "home", "over", "out", "dash", "dashed", "dashes",
    ])
}
