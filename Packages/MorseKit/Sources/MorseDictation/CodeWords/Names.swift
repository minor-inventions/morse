import Foundation
import MorseSpeech

/// A run of words right before a code noun is that thing's name: "the speech
/// to text protocol" → `the SpeechToText protocol`, "the get user by id
/// function" → `the getUserById function`, "the inserter enum" → `the
/// Inserter enum`. Types get Pascal case, functions and values camel case.
///
/// The name runs back to the first word that can't be in one ("the",
/// "rename", "new"). Small words like "to" and "by" count only when the run
/// started at "the" or "a", so "move clipboard restore out of the inserter
/// enum" names only `Inserter`. One word is a name only before a type noun
/// ("the inserter enum"): "the sort function" is already written right.
enum Names {
    /// Nouns whose name is a type, in Pascal case. Not "package" or "interface":
    /// "the birthday party package" and "the graphical user interface" are English.
    static let types: Set<String> = [
        "class", "classes", "struct", "structs", "enum", "enums", "protocol", "protocols", "actor", "actors",
        "trait", "traits", "component", "components",
    ]
    /// Type nouns that make even one word a name: "the inserter enum".
    static let typesForOneWord: Set<String> = ["class", "struct", "enum"]
    /// Words that are a kind of class, not its name: Kotlin's "data class", Scala's "case class".
    static let notOneWordNames: Set<String> = ["data", "sealed", "case", "value", "inline", "companion", "enum"]
    /// Nouns whose name is a function or a value, in camel case.
    static let values: Set<String> = [
        "function", "functions", "method", "methods", "func", "variable", "variables", "var", "property",
        "properties", "prop", "props", "param", "params", "parameter", "parameters", "argument", "arguments",
        "field", "fields", "callback", "callbacks", "handler", "handlers", "hook", "hooks", "getter", "setter",
    ]
    /// The nouns that only mean code, for the chat apps, where people also write
    /// plain English: "the wedding function", "a strong personality trait", "the
    /// Montreal climate protocol", "the time management method".
    static let codeOnly: Set<String> = [
        "struct", "structs", "enum", "enums", "func", "var", "prop", "props", "param", "params", "callback",
        "callbacks", "getter", "setter",
    ]

    /// A cue at the start of a take, with a clear end to the name. Never
    /// take a prefix of a longer sentence or an instruction about casing.
    private static let cue = try! NSRegularExpression(
        pattern: #"(?i)^(name it )?(?:lower )?camel ?case ([a-z][a-z0-9]*(?: [a-z][a-z0-9]*){1,3})(?=$|[.,!?](?: |$))"#)

    private static let discussion = Vocabulary.function.union([
        "case", "camelcase", "snake", "pascal", "kebab", "versus", "vs", "means", "naming", "convention",
        "conventions", "style", "example", "examples",
    ])

    static func explicitCamel(_ text: String) -> [Edit] {
        TextRules.edits(cue, in: text) { match, _ in
            let parts = match[2].split(separator: " ").map(String.init)
            guard !parts.contains(where: { discussion.contains($0.lowercased()) }) else { return nil }
            return match[1] + camel(parts)
        }
    }

    /// In a terminal or an editor, every code noun names what's before it.
    static func edits(_ text: String) -> [Edit] { edits(text, nouns: types.union(values)) }

    /// In a chat app, only the nouns that can't be English.
    static func chatEdits(_ text: String) -> [Edit] { edits(text, nouns: codeOnly) }

    /// Longest name, in words.
    static let mostWords = 6

    private struct Word {
        let text: String
        let range: NSRange
    }

    private static func edits(_ text: String, nouns: Set<String>) -> [Edit] {
        let words = Self.words(in: text)
        let source = text as NSString
        var edits: [Edit] = []
        var claimed = 0  // words before this index are already part of an edit
        for (index, noun) in words.enumerated() {
            let kind = noun.text.lowercased()
            let isType = types.contains(kind)
            guard nouns.contains(kind), let run = nameRun(before: index, in: words, text: source),
                run.lowerBound >= claimed
            else { continue }
            let parts = parts(of: words[run].map(\.text))
            let oneWordOK = typesForOneWord.contains(kind) && !notOneWordNames.contains(parts.first?.lowercased() ?? "")
            guard parts.count > 1 || (oneWordOK && parts.count == 1) else { continue }
            let written = isType ? pascal(parts) : camel(parts)
            let start = words[run.lowerBound].range.location
            let end = NSMaxRange(words[run.upperBound - 1].range)
            let range = NSRange(location: start, length: end - start)
            guard source.substring(with: range) != written else { continue }
            edits.append(Edit(range: start..<end, replacement: written))
            claimed = index
        }
        return edits
    }

    /// The words that make the name before the noun at `index`, or nil.
    private static func nameRun(before index: Int, in words: [Word], text: NSString) -> Range<Int>? {
        var start = index
        var bounded = false  // the run starts right after "the", "a"…
        while start > 0, index - start < mostWords + 2 {
            let previous = words[start - 1]
            // Only spaces between words: a comma or a full stop ends the name.
            let gap = text.substring(
                with: NSRange(
                    location: NSMaxRange(previous.range),
                    length: words[start].range.location - NSMaxRange(previous.range)))
            guard gap == " " else { break }
            let lower = previous.text.lowercased()
            if Vocabulary.determiners.contains(lower) {
                bounded = true
                break
            }
            // Spelled letters ("by I D") count, even "I", when they run together.
            let spelled = previous.text.count == 1 && words[start].text.count == 1 && start < index
            guard isPart(previous.text) || spelled else { break }
            start -= 1
        }
        var run = start..<index
        guard !run.isEmpty else { return nil }
        // Connectors and verbs can be inside a name ("the get user by id function",
        // "the on change prop"), but only when "the" or "a" starts it. Without one
        // they're where the sentence went on: "restore out of inserter enum".
        if !bounded, let last = run.last(where: { !Vocabulary.isName(words[$0].text) && !isSpelled(words, $0) }) {
            run = (last + 1)..<index
        }
        // A name doesn't start or end with a connector, except React's leading "on".
        let isConnector = { (i: Int) in Vocabulary.connectors.contains(words[i].text.lowercased()) }
        while let first = run.first, isConnector(first), !(words[first].text.lowercased() == "on" && run.count > 1) {
            run = (first + 1)..<index
        }
        guard !run.isEmpty, !isConnector(run.upperBound - 1), run.count <= mostWords else { return nil }
        return run
    }

    /// A word that can be in a name once "the" starts it: a name, a connector or a verb.
    private static func isPart(_ word: String) -> Bool {
        let lower = word.lowercased()
        return Vocabulary.isName(word) || Vocabulary.connectors.contains(lower)
            || (Vocabulary.verbs.contains(lower) && word.allSatisfy(\.isLetter))
    }

    private static func isSpelled(_ words: [Word], _ index: Int) -> Bool {
        guard words[index].text.count == 1 else { return false }
        return (index > 0 && words[index - 1].text.count == 1)
            || (index + 1 < words.count && words[index + 1].text.count == 1)
    }

    /// Words with spelled letters merged: ["get", "user", "by", "I", "D"] →
    /// ["get", "user", "by", "id"].
    private static func parts(of words: [String]) -> [String] {
        var parts: [String] = []
        var letters = ""
        for word in words {
            if word.count == 1, word.first?.isLetter == true {
                letters += word
                continue
            }
            if !letters.isEmpty { parts.append(letters.count > 1 ? letters.lowercased() : letters) }
            letters = ""
            parts.append(word)
        }
        if !letters.isEmpty { parts.append(letters.count > 1 ? letters.lowercased() : letters) }
        return parts
    }

    /// `SpeechToText`. Acronyms stay in capitals: `URLSession`.
    private static func pascal(_ parts: [String]) -> String {
        parts.map(upperFirst).joined()
    }

    /// `getUserById`. The first part is all lowercase, even an acronym: `urlParser`.
    private static func camel(_ parts: [String]) -> String {
        guard let first = parts.first else { return "" }
        let head = first == first.uppercased() ? first.lowercased() : lowerFirst(first)
        return head + parts.dropFirst().map(upperFirst).joined()
    }

    private static func upperFirst(_ part: String) -> String {
        guard let first = part.first else { return part }
        return first.uppercased() + part.dropFirst()
    }

    private static func lowerFirst(_ part: String) -> String {
        guard let first = part.first else { return part }
        return first.lowercased() + part.dropFirst()
    }

    private static let word = try! NSRegularExpression(pattern: #"[A-Za-z0-9][A-Za-z0-9_'’]*"#)  // A fixed pattern.

    private static func words(in text: String) -> [Word] {
        let regex = word
        let source = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: source.length)).map {
            Word(text: source.substring(with: $0.range), range: $0.range)
        }
    }
}
