import Foundation
import MorseSpeech

extension TextRules {
    public static let nearMiss = "code-near-miss"
    public static let protected: Set<String> = [spelling, nearMiss]

    /// Keep spelling and project matches intact through both dictation rule passes.
    public func apply(to revision: Revision, in place: Place) -> Revision {
        apply(to: revision, in: place, protecting: Self.protected)
    }

    /// Morse's rules, in the order they run.
    public static let standard = TextRules([
        // Numbers first: "localhost five thousand" → "localhost 5000" → localhost:5000.
        TextRule(id: "numbers", edits: SpokenRules.anchoredNumbers),
        TextRule(id: "http-codes", edits: SpokenRules.httpCodes),
        TextRule(id: "long-flags", edits: SpokenRules.longFlags),
        TextRule(id: "short-flags", edits: SpokenRules.shortFlags),
        TextRule(id: "ports", edits: CodeRules.ports),
        TextRule(id: "underscores", edits: CodeRules.underscores),
        TextRule(id: "dot-files", edits: CodeRules.dotFiles),
        TextRule(id: "attributes", edits: CodeRules.attributes),
    ])
}

/// Code that follows a pattern rather than a list: a port after localhost,
/// words joined by a said "underscore", a dot file, an attribute. Runs after
/// the word lists, on what the speech model wrote, in code places only.
///
/// Each rule needs something that never happens in plain English ("the at",
/// "underscore" between two names), so ordinary sentences come through as said.
enum CodeRules {
    /// "local host3000", "localhost 8080", "localhost colon 5173", "localhost: 5000" → localhost:3000.
    static func ports(_ text: String) -> [Edit] {
        TextRules.edits(#"(?i)\blocal ?host(?:: ?| colon | ?)(\d{2,5})\b"#, in: text) { "localhost:\($0[1])" }
    }

    /// "test underscore pipeline" → test_pipeline, "a p. i. underscore key" → API_KEY.
    /// Capitals when the first part is spelled letters or an acronym, else lowercase.
    static func underscores(_ text: String) -> [Edit] {
        let letters = #"(?:\b[A-Za-z]\.? ){2,}"#  // "a p. i. " or "A P I "
        let word = #"\b[A-Za-z][A-Za-z0-9]*"#
        let pattern = "(\(letters)|\(word)\\s)(?:underscore\\s+\(word)(?:\\s|$|(?=[.,;:!?])))+"
        return TextRules.edits(pattern, in: text) { match in
            var parts = match[0].components(separatedBy: "underscore").map {
                $0.trimmingCharacters(in: .whitespaces)
            }
            let first = parts[0]
            let spelled = first.split(separator: " ").count > 1
            if spelled { parts[0] = first.filter(\.isLetter) }
            // "to underscore the point": a verb, not a name.
            if notNames.contains(parts[0].lowercased()) || parts.dropFirst().contains(where: notNames.contains) {
                return nil
            }
            let shouting = spelled || (first.count > 1 && first == first.uppercased())
            let joined = parts.joined(separator: "_")
            let trailing = match[0].last?.isWhitespace == true ? " " : ""
            return (shouting ? joined.uppercased() : joined.lowercased()) + trailing
        }
    }

    /// Words either side of a said "underscore" that mean it's the verb.
    private static let notNames: Set<String> = [
        "to", "will", "would", "i", "we", "they", "you", "also", "really", "just", "must", "should", "can",
        "could", "might", "may", "it", "this", "that", "which", "did", "does", "do", "only", "further",
        "the", "a", "an", "how", "why", "what", "its", "my", "our", "your", "their", "his", "her", "them",
        "these", "those", "both", "all", "every", "each", "any", "some", "please", "then", "and", "or", "but",
        "so", "not", "never", "always",
    ]

    /// "the.env" → "the .env": the model glues a said "dot" onto the word before,
    /// which is right for "AppModel.swift" but not for a dot file after "the".
    static func dotFiles(_ text: String) -> [Edit] {
        let before = "the|a|an|in|to|into|this|that|your|my|our|of|from|and|or|with|its"
        let files = "env|gitignore|zshrc|bashrc|npmrc|nvmrc|dockerignore|prettierrc|eslintrc|editorconfig|github"
        return TextRules.edits("(?i)\\b(\(before))\\.(\(files))\\b", in: text) { "\($0[1]) .\($0[2])" }
    }

    /// "the at state wrapper" → "the @State wrapper". After "the", "a" or "an",
    /// "at" can't be the preposition, so it's an attribute or decorator.
    static func attributes(_ text: String) -> [Edit] {
        TextRules.edits(#"\b([Tt]he|[Aa]n?) at ([a-z][a-z]+)\b"#, in: text) { match in
            let name = match[2]
            if notAttributes.contains(name) { return nil }
            let written = lowercaseAttributes.contains(name) ? name : name.prefix(1).uppercased() + name.dropFirst()
            return "\(match[1]) @\(written)"
        }
    }

    /// "the at sign": about the character, not an attribute.
    private static let notAttributes: Set<String> = ["sign", "symbol", "character", "least", "most", "all"]

    /// Swift attributes and Python decorators written in lowercase. Others are
    /// capitalized, like Swift's property wrappers and Java's annotations.
    private static let lowercaseAttributes: Set<String> = [
        "objc", "escaping", "available", "autoclosure", "inlinable", "frozen", "testable", "preconcurrency",
        "unknown", "main", "discardableresult", "property", "staticmethod", "classmethod", "dataclass",
        "abstractmethod", "override", "cache", "wraps", "contextmanager", "pytest",
    ]
}
