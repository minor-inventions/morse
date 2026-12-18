import Foundation
import MorseSpeech

/// A said dot between two names is member access: "recorder dot stop" →
/// `recorder.stop`, "audio dot loudness" → `audio.loudness`, and "recorder.
/// stop", which is how the speech model often writes it. Case stays as heard:
/// whether `audio` is a type or a value only the code knows, and the
/// project's and the screen's names (the spelling stage) say which.
enum Members {
    /// A dot and a space count only before a lowercase letter: before a capital
    /// it ends a sentence.
    private static let pattern = try! NSRegularExpression(  // A fixed pattern; CodeWordsTests run it.
        pattern:
            #"(?<![A-Za-z0-9_.@#/-])[A-Za-z][A-Za-z0-9_]*(?:(?: [Dd]ot |\. (?=[a-z]))[A-Za-z][A-Za-z0-9_]*)+(?![A-Za-z0-9_])"#
    )

    static func edits(_ text: String) -> [Edit] { edits(text, pattern: pattern) }

    /// Words before "dot" that make it the noun: "polka dot dress", "a red dot".
    static let notReceivers: Set<String> = [
        "polka", "red", "green", "blue", "yellow", "black", "white", "orange", "purple", "pink", "gray", "grey",
        "little", "tiny", "small", "big", "single", "laser", "bright", "dark", "connect", "join",
    ]

    private static func edits(_ text: String, pattern: NSRegularExpression) -> [Edit] {
        TextRules.edits(pattern, in: text) { match, _ in
            let parts = match[0].replacingOccurrences(of: " dot ", with: ".").replacingOccurrences(
                of: " Dot ", with: "."
            )
            .replacingOccurrences(of: ". ", with: ".").split(separator: ".")
            // "the dot", "it. then": a part that only joins words means it's English.
            guard parts.count > 1, parts.allSatisfy({ !Vocabulary.function.contains($0.lowercased()) }),
                !notReceivers.contains(parts[0].lowercased())
            else { return nil }
            // A spoken "dot product" is math, even after a name like "vector".
            if !match[0].contains(". "), ["product", "products"].contains(parts[1].lowercased()) { return nil }
            // "It failed. retry later", "Let's go. go": before a dot and a space, a verb
            // or a past tense ends a sentence the model didn't capitalize.
            if match[0].contains(". ") {
                let first = parts[0].lowercased()
                if Vocabulary.verbs.contains(first) || first.hasSuffix("ed") || first.hasSuffix("ing") { return nil }
            }
            let joined = parts.joined(separator: ".")
            return joined == match[0] ? nil : joined
        }
    }
}
