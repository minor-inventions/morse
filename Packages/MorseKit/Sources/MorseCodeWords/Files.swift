import Foundation
import MorseCore

/// File names: the words before a said (or written) dot and a file extension
/// become one name, cased the way that language names its files.
/// "open app model dot swift" → `open AppModel.swift`, "test helpers dot py"
/// → `test_helpers.py`, "project y m l" → `project.yml`.
enum Files {
    /// Extensions whose files are named like types: `AppModel.swift`.
    static let pascal: Set<String> = ["swift", "kt", "kts", "java", "cs"]
    /// Pascal case only for two words or more: `UserCard.tsx`, but `index.tsx`.
    static let components: Set<String> = ["tsx", "jsx", "vue", "svelte"]
    /// Extensions whose files are snake case: `test_helpers.py`.
    static let snake: Set<String> = ["py", "rb", "rs", "go", "dart"]
    /// Others only get their dot fixed; their casing varies too much to guess.
    static let other: Set<String> = [
        "ts", "js", "mjs", "cjs", "json", "yml", "yaml", "toml", "md", "mdx", "txt", "sh", "zsh", "css",
        "scss", "html", "xml", "plist", "sql", "cpp", "csv",
    ]
    /// How the speech model writes some extensions.
    static let heardAs: [String: String] = ["pie": "py", "pi": "py", "jason": "json"]
    /// Spelled extensions: "t s x", "y m l".
    static let spelled = [
        "t s x", "j s x", "y m l", "y a m l", "j s o n", "m d", "t x t", "p y", "t s", "j s", "s h",
        "r b", "r s", "k t", "c s s", "m d x", "c p p",
    ]
    /// Spelled extensions that count without a said "dot" (the model often
    /// drops it before letters): three letters, which ordinary speech doesn't
    /// spell right after a name.
    static let spelledWithoutDot = ["t s x", "y m l", "t x t"]
    /// Single-word files that stay lowercase: `main.swift`.
    static let lowercaseStems: Set<String> = ["main"]
    /// Documents named in capitals: `README.md`.
    static let shouted: Set<String> = [
        "readme", "agents", "claude", "license", "changelog", "contributing", "security", "authors",
        "codeowners", "todo", "notice",
    ]

    /// Up to this many words before the extension make the name.
    static let mostWords = 4

    static func edits(_ text: String) -> [Edit] {
        var found = TextRules.edits(withDot, in: text) { match, _ in name(match) }
        let taken = found.map(\.range)
        found += TextRules.edits(withoutDot, in: text) { match, _ in name(match) }
            .filter { edit in !taken.contains { $0.overlaps(edit.range) } }
        return found
    }

    /// "model dot swift", "model.swift", "model. swift" (only lowercase after a
    /// dot and a space, or it's the next sentence), "model dot t s x".
    private static let withDot = compiled(
        #"(?: [Dd]ot |\.|\. (?=[a-z]))((?i:"#
            + (pascal.union(components).union(snake).union(other).union(heardAs.keys))
            .sorted { $0.count > $1.count }.joined(separator: "|") + ")|"
            + spelled.sorted { $0.count > $1.count }.map(spelledPattern).joined(separator: "|") + ")")

    /// "project y m l": the model often drops the dot before spelled letters.
    private static let withoutDot = compiled(
        " (" + spelledWithoutDot.map(spelledPattern).joined(separator: "|") + ")")

    /// Up to eight words, then `separatorAndExtension`, then: not more letters,
    /// a dot after if there is one, and whether a lowercase word follows (then a
    /// dot after a spelled extension is the spelling's, not a full stop).
    private static func compiled(_ separatorAndExtension: String) -> NSRegularExpression {
        let word = #"[A-Za-z][A-Za-z0-9_]*"#
        let pattern = "((?:\(word) ){0,7}\(word))" + separatorAndExtension + #"(?![A-Za-z0-9_])(\.?)(?=( [a-z])?)"#
        return try! NSRegularExpression(pattern: pattern)  // A fixed pattern; CodeWordsTests run it.
    }

    /// "t s x" as a pattern that takes "t s x", "T S X", "t. s. x" and "tsx".
    private static func spelledPattern(_ letters: String) -> String {
        let parts = letters.split(separator: " ").map { "[\($0.lowercased())\($0.uppercased())]" }
        return parts.joined(separator: #"\.? ?"#)
    }

    /// The file name for one match, or nil to leave it.
    /// Groups: 1 the words before, 2 the extension as heard, 3 a dot after
    /// it, 4 a space and a lowercase letter after that.
    private static func name(_ match: [String]) -> String? {
        let before = match[1].split(separator: " ")
        // The name is the run of name-like words right before the extension.
        let stem = Array(before.reversed().prefix { Vocabulary.isName($0) }.prefix(mostWords).reversed())
        guard !stem.isEmpty else { return nil }
        let heard = match[2]
        let squeezed = heard.filter(\.isLetter).lowercased()
        let ext = heardAs[squeezed] ?? squeezed
        let all = pascal.union(components).union(snake).union(other)
        guard all.contains(ext) else { return nil }
        // One letter before a dot is an abbreviation ("p.m."), not a file.
        guard stem.count > 1 || stem[0].count > 1 else { return nil }
        let written = stemWritten(stem.map(String.init), ext: ext)
        // A spelled extension's last letter carries a dot the model added
        // ("y m. l. not"). Before a lowercase word it's the spelling's: drop it.
        let spelledEnd = heard.count > ext.count && !match[4].isEmpty
        let after = spelledEnd ? "" : match[3]
        let kept = before.dropLast(stem.count).map { $0 + " " }.joined()
        let replacement = kept + written + "." + ext + after
        return replacement == match[0] ? nil : replacement
    }

    private static func stemWritten(_ words: [String], ext: String) -> String {
        if words.count == 1 {
            let word = words[0]
            if shouted.contains(word.lowercased()), ["md", "txt", "mdx"].contains(ext) { return word.uppercased() }
            if pascal.contains(ext), !lowercaseStems.contains(word.lowercased()) { return capitalized(word) }
            return word
        }
        if pascal.contains(ext) || components.contains(ext) { return words.map(capitalized).joined() }
        if snake.contains(ext) { return words.map { $0.lowercased() }.joined(separator: "_") }
        if ["md", "txt"].contains(ext), shouted.contains(words.joined().lowercased()) {
            return words.joined().uppercased()
        }
        return words.joined(separator: " ")
    }

    /// First letter up, the rest as written: "model" → "Model", "iOS" → "IOS" is avoided
    /// by keeping words that already have a capital inside.
    static func capitalized(_ word: String) -> String {
        guard let first = word.first else { return word }
        return first.uppercased() + word.dropFirst()
    }
}
