import Foundation

/// Code that follows a pattern rather than a list: a port after localhost,
/// words joined by a said "underscore", a dot file, an attribute. Runs after
/// the word lists, on what the speech model wrote.
///
/// Each rule needs something that never happens in plain English ("the at",
/// "underscore" between two names), so ordinary sentences come through as said.
public enum CodePatterns {
    public static func apply(_ text: String) -> String {
        var text = ports(text)
        text = underscores(text)
        text = dotFiles(text)
        return attributes(text)
    }

    /// "local host3000", "localhost 8080", "localhost colon 5173" → localhost:3000.
    static func ports(_ text: String) -> String {
        replace(#"(?i)\blocal ?host(?::| colon | ?)(\d{2,5})\b"#, in: text) { "localhost:\($0[1])" }
    }

    /// "test underscore pipeline" → test_pipeline, "a p. i. underscore key" → API_KEY.
    /// Capitals when the first part is spelled letters or an acronym, else lowercase.
    static func underscores(_ text: String) -> String {
        let letters = #"(?:\b[A-Za-z]\.? ){2,}"#  // "a p. i. " or "A P I "
        let word = #"\b[A-Za-z][A-Za-z0-9]*"#
        let pattern = "(\(letters)|\(word)\\s)(?:underscore\\s+\(word)(?:\\s|$|(?=[.,;:!?])))+"
        return replace(pattern, in: text) { match in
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
    static func dotFiles(_ text: String) -> String {
        let before = "the|a|an|in|to|into|this|that|your|my|our|of|from|and|or|with|its"
        let files = "env|gitignore|zshrc|bashrc|npmrc|nvmrc|dockerignore|prettierrc|eslintrc|editorconfig|github"
        return replace("(?i)\\b(\(before))\\.(\(files))\\b", in: text) { "\($0[1]) .\($0[2])" }
    }

    /// "the at state wrapper" → "the @State wrapper". After "the", "a" or "an",
    /// "at" can't be the preposition, so it's an attribute or decorator.
    static func attributes(_ text: String) -> String {
        replace(#"\b([Tt]he|[Aa]n?) at ([a-z][a-z]+)\b"#, in: text) { match in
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

    /// Replaces each match with what `transform` returns, or leaves it if nil.
    /// `transform` gets the whole match, then each group ("" if it didn't take part).
    private static func replace(_ pattern: String, in text: String, _ transform: ([String]) -> String?)
        -> String
    {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return text }
        let source = text as NSString
        var out = ""
        var copied = 0
        for match in regex.matches(in: text, range: NSRange(location: 0, length: source.length)) {
            let groups = (0..<match.numberOfRanges).map { index in
                let range = match.range(at: index)
                return range.location == NSNotFound ? "" : source.substring(with: range)
            }
            guard let replacement = transform(groups) else { continue }
            out += source.substring(with: NSRange(location: copied, length: match.range.location - copied))
            out += replacement
            copied = match.range.location + match.range.length
        }
        return out + source.substring(from: copied)
    }
}
