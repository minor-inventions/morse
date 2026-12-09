import Foundation
import MorseCore

/// Names the speech model almost heard: "app modal dot switch" → `AppModel.swift`, when
/// `AppModel.swift` is a real name in the project or on screen. Only the names it's given
/// (the context's: the project's files and declarations, and code names near the cursor)
/// are ever written, so it can't invent one.
///
/// It fires only on a close match, word by word, and only when it's sure:
/// - the name is two words or more said ("app model"), never one, so a single
///   English word ("model", "switch") is never changed on its own;
/// - every word heard is the name's word or a near miss of it, and at least one is
///   exactly right, so "next rules" never becomes `TextRules`;
/// - near misses are a vowel heard wrong ("modal" for "model"), one letter off in a
///   longer word, or a file extension the model often mishears ("switch" for "swift");
/// - two different names matching the same words equally well is a tie, and a tie
///   leaves the words as said.
/// It never writes over what a word list wrote (the user's and the project's exact
/// matches), and records its edits as `nearMiss`, never the words.
/// docs/adr/0019-code-words-the-speech-model-misheard-are-matched-to-real-names.md
public struct NearMisses: Sendable {
    /// The source its changes are recorded as. Later stages don't write inside them.
    public static let source = TextRules.nearMiss

    /// Places it runs: where code is typed or talked about.
    public static let places = Place.code

    struct Name: Sendable {
        let written: String
        /// How it's said, word by word; "dot" for a dot.
        let said: [String]
    }

    private let names: [Name]
    /// Each said word, and the names it's in at which position. A match needs one word
    /// heard exactly, so only names sharing a word with the text are ever compared.
    private let byWord: [String: [(name: Int, position: Int)]]
    /// Code names a word list may already have written, as said: `AppModel` → "app model",
    /// so "AppModel dot switch" can still become `AppModel.swift`.
    private let spelledAs: [String: [String]]

    public init(names list: WordList) {
        var names: [Name] = []
        var byWord: [String: [(name: Int, position: Int)]] = [:]
        var spelledAs: [String: [String]] = [:]
        for entry in list.entries {
            let said = entry.said.split(separator: " ").map(String.init)
            guard Self.isMatchable(said: said, written: entry.written) else { continue }
            if entry.written.allSatisfy({ $0.isLetter || $0.isNumber }), spelledAs[entry.written] == nil {
                spelledAs[entry.written] = said
            }
            for (position, word) in said.enumerated() where word != "dot" && word.count > 1 {
                byWord[word, default: []].append((names.count, position))
            }
            names.append(Name(written: entry.written, said: said))
        }
        self.names = names
        self.byWord = byWord
        self.spelledAs = spelledAs
    }

    public var isEmpty: Bool { names.isEmpty }

    /// Two said words or more, besides "dot" and spelled letters, and a written form with
    /// something only code has: a capital inside, an underscore or a dot.
    static func isMatchable(said: [String], written: String) -> Bool {
        let words = said.filter { $0 != "dot" && $0 != "underscore" && $0.count > 1 }
        guard words.count >= 2, said.count <= 8, words.joined().count >= 6 else { return false }
        guard said.allSatisfy({ $0.allSatisfy(\.isLetter) }) else { return false }
        let inner = written.dropFirst()
        return inner.contains(where: \.isUppercase) || written.contains("_") || written.contains(".")
    }

    /// Writes the near misses in `revision`, never inside what a word list wrote, except
    /// to finish a name of this list that the list started ("AppModel dot switch").
    public func apply(to revision: Revision, in place: Place) -> Revision {
        guard Self.places.contains(place), !names.isEmpty else { return revision }
        let text = revision.text as NSString
        let guarded = revision.changes.filter { $0.source == TextRules.spelling }.map(\.range)
        let edits = edits(revision.text).filter { edit in
            !guarded.contains { span in
                guard edit.range.overlaps(span) else { return false }
                let inside = edit.range.lowerBound <= span.lowerBound && span.upperBound <= edit.range.upperBound
                return !(inside && spelledAs[text.substring(with: NSRange(span))] != nil)
            }
        }
        var revision = revision
        revision.apply(edits, as: Self.source)
        return revision
    }

    /// The edits for `text`: left to right, the longest name first at each word.
    func edits(_ text: String) -> [Edit] {
        let tokens = tokens(in: text)
        guard !tokens.isEmpty else { return [] }
        let units = Array(text.utf16)
        // Names that share a word with the text, by where they'd start.
        var starts: [Int: Set<Int>] = [:]
        for (index, token) in tokens.enumerated() where !token.isDot {
            for (name, position) in byWord[token.word] ?? [] {
                let start = index - position
                guard start >= 0, start + names[name].said.count <= tokens.count else { continue }
                starts[start, default: []].insert(name)
            }
        }
        var edits: [Edit] = []
        var index = 0
        while index < tokens.count {
            let candidates = (starts[index] ?? []).map { names[$0] }
            var matched = 0
            for length in Set(candidates.map(\.said.count)).sorted(by: >) {
                let window = tokens[index..<(index + length)]
                guard Self.isWhole(window), Self.isOneRun(window, in: units),
                    let written = Self.best(for: Array(window), among: candidates.filter { $0.said.count == length })
                else { continue }
                edits.append(
                    Edit(range: window.first!.range.lowerBound..<window.last!.range.upperBound, replacement: written))
                matched = length
                break
            }
            index += max(matched, 1)
        }
        return edits
    }

    /// The one name `window` is a near miss of, or nil if none, a tie, or exact.
    private static func best(for window: [Token], among candidates: [Name]) -> String? {
        var bestCost = Int.max
        var winners = Set<String>()
        for name in candidates {
            guard let cost = cost(window, name) else { continue }
            if cost < bestCost {
                bestCost = cost
                winners = [name.written]
            } else if cost == bestCost {
                winners.insert(name.written)
            }
        }
        // Zero is an exact match: the word lists' job, and they already had their turn.
        guard bestCost > 0, winners.count == 1 else { return nil }
        return winners.first
    }

    /// How far `window` is from `name`, or nil if any word isn't close enough.
    static func cost(_ window: [Token], _ name: Name) -> Int? {
        var cost = 0
        var exactWords = 0
        for (position, token) in window.enumerated() {
            let said = name.said[position]
            if said == "dot" {
                guard token.isDot else { return nil }
                continue
            }
            guard !token.isDot else { return nil }
            if token.word == said {
                if said.count > 1 { exactWords += 1 }
                continue
            }
            // A word the list already wrote is exact or nothing.
            guard token.part == nil else { return nil }
            let afterDot = position > 0 && name.said[position - 1] == "dot"
            guard let miss = missCost(token.word, said, key: token.key, afterDot: afterDot) else { return nil }
            cost += miss
        }
        guard exactWords >= 1 else { return nil }
        return cost
    }

    /// How a heard word can miss the word it stands for.
    static func missCost(_ heard: String, _ said: String, key heardKey: String, afterDot: Bool) -> Int? {
        // A file extension: the model writes the words it knows. Only right after a dot.
        if afterDot, extensionMishearings[said]?.contains(heard) == true { return 1 }
        // Short words are too easy to confuse: "at" and "it", "to" and "do".
        guard said.count >= 4, heard.count >= 4 else { return nil }
        // "dictation" for "dictations", "recorded" for "recorder": another English word
        // from the same stem, not a mishearing.
        guard stem(heard) != stem(said), !heard.hasPrefix(said), !said.hasPrefix(heard) else { return nil }
        let letters = distance(heard, said)
        guard letters <= 2 else { return nil }
        let saidKey = key(said)
        // A vowel heard wrong: "modal" for "model", "speach" for "speech".
        if heardKey == saidKey { return 1 }
        // A sound off in a longer word: "parapet" for "parakeet".
        if said.count >= 6, distance(heardKey, saidKey) <= 1 { return 2 }
        return nil
    }

    /// A word without its English ending: "recorded" and "recorder" are both "record".
    static func stem(_ word: String) -> String {
        for ending in ["ings", "ing", "ers", "er", "ed", "es", "ly", "s", "d"]
        where word.hasSuffix(ending) && word.count - ending.count >= 3 {
            return String(word.dropLast(ending.count))
        }
        return word
    }

    /// File extensions as the speech model mishears them after a dot. Each one is a real
    /// word, so it only counts inside a name that matches otherwise.
    static let extensionMishearings: [String: Set<String>] = [
        "swift": ["switch", "shift", "swiss", "sweet"],
        "json": ["jason", "jayson", "just", "justin"],
        "yaml": ["camel", "yamal"],
        "toml": ["tomel", "tamil"],
    ]

    /// A word's sound, roughly: consonants only after the first letter, similar sounds
    /// folded together, doubles collapsed. "model" and "modal" are both "mdl".
    static func key(_ word: String) -> String {
        var text = word.lowercased()
        for (from, to) in [("tch", "ch"), ("ph", "f"), ("ck", "k"), ("wh", "w"), ("dg", "j"), ("q", "k"), ("z", "s")] {
            text = text.replacingOccurrences(of: from, with: to)
        }
        var out = ""
        for (index, character) in text.enumerated() {
            if index > 0, "aeiouy".contains(character) { continue }
            if out.last == character { continue }
            out.append(character)
        }
        return out
    }

    /// Levenshtein distance between two short words.
    static func distance(_ a: String, _ b: String) -> Int {
        let a = Array(a)
        let b = Array(b)
        var previous = Array(0...b.count)
        for (i, x) in a.enumerated() {
            var row = [i + 1]
            for (j, y) in b.enumerated() {
                row.append(min(previous[j] + (x == y ? 0 : 1), previous[j + 1] + 1, row[j] + 1))
            }
            previous = row
        }
        return previous[b.count]
    }

    // MARK: - Words in the text

    struct Token: Sendable {
        /// Lowercased; "dot" for a dot written between two words.
        let word: String
        let key: String
        /// UTF-16 offsets. The parts of a name a word list wrote share its range.
        let range: Range<Int>
        /// A dot: said ("dot") or written between words ("modal.switch").
        let isDot: Bool
        /// For a name a word list wrote (`AppModel`): which of its said words this is, of how many.
        var part: (index: Int, of: Int)? = nil
    }

    /// Words, and a dot written between two words as a word of its own. A dot that ends a
    /// sentence (". " then a capital) isn't one. A name this list holds that a word list
    /// already wrote counts as the words it's said in.
    func tokens(in text: String) -> [Token] {
        let units = Array(text.utf16)
        var tokens: [Token] = []
        var index = 0
        func isLetter(_ unit: UInt16) -> Bool {
            guard let scalar = Unicode.Scalar(unit) else { return false }
            return CharacterSet.alphanumerics.contains(scalar) || unit == 0x27  // '
        }
        while index < units.count {
            if isLetter(units[index]) {
                let start = index
                while index < units.count, isLetter(units[index]) { index += 1 }
                let original = String(utf16CodeUnits: Array(units[start..<index]), count: index - start)
                if let said = spelledAs[original] {
                    for (part, word) in said.enumerated() {
                        tokens.append(
                            Token(
                                word: word, key: Self.key(word), range: start..<index, isDot: word == "dot",
                                part: (part, said.count)))
                    }
                    continue
                }
                let word = original.lowercased()
                tokens.append(Token(word: word, key: Self.key(word), range: start..<index, isDot: word == "dot"))
                continue
            }
            if units[index] == 0x2E, let last = tokens.last, !last.isDot, last.range.upperBound == index {  // "."
                // "modal.switch" or "modal. switch", not "done. Next".
                var next = index + 1
                while next < units.count, units[next] == 0x20 { next += 1 }
                let spaced = next > index + 1
                if next < units.count, isLetter(units[next]),
                    !(spaced && Unicode.Scalar(units[next]).map { CharacterSet.uppercaseLetters.contains($0) } == true)
                {
                    tokens.append(Token(word: "dot", key: "", range: index..<(index + 1), isDot: true))
                }
            }
            index += 1
        }
        return tokens
    }

    /// Whether `window` holds whole words: it doesn't start or end inside a name a word list wrote.
    static func isWhole(_ window: ArraySlice<Token>) -> Bool {
        let startsWhole = window.first?.part.map { $0.index == 0 } ?? true
        let endsWhole = window.last?.part.map { $0.index == $0.of - 1 } ?? true
        return startsWhole && endsWhole
    }

    /// Whether the words of `window` follow on from each other as one phrase: only spaces,
    /// hyphens or the dots already taken as tokens between them. Never across a comma, a
    /// sentence end or a line.
    static func isOneRun(_ window: ArraySlice<Token>, in units: [UInt16]) -> Bool {
        var previous: Token?
        for token in window {
            defer { previous = token }
            guard let previous, previous.range != token.range else { continue }
            let gap = units[previous.range.upperBound..<token.range.lowerBound]
            if !gap.allSatisfy({ $0 == 0x20 || $0 == 0x2D }) { return false }  // space, hyphen
        }
        return true
    }
}
