import Foundation

/// Words Morse should spell the way you write them: "use effect" → `useEffect`.
///
/// Lists come from several places (the starter list, your own file, and later
/// fixes Morse learns and your project's names) and are combined with `adding`.
/// A list is plain text, one entry per line:
///
///     # Comments start with "# ".
///     use effect -> useEffect
///     app model dot swift → AppModel.swift
public struct WordList: Hashable, Sendable {
    public struct Entry: Hashable, Sendable {
        /// How it's said, in plain lowercase words: "use effect", "dot swift", "g h".
        public let said: String
        /// How it's written: "useEffect", ".swift", "gh".
        public let written: String

        public init(said: String, written: String) {
            self.said = Self.normalized(said)
            self.written = written
        }

        /// How a said phrase is compared: lowercase, single spaces.
        public static func normalized(_ said: String) -> String {
            said.split(whereSeparator: \.isWhitespace).joined(separator: " ").lowercased()
        }

        /// One line of the plain-text format, or nil for comments, blanks and
        /// anything else that isn't an entry.
        public init?(line: some StringProtocol) {
            let line = line.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line == "#" || line.hasPrefix("# ") { return nil }
            guard let arrow = line.range(of: "->") ?? line.range(of: "→") else { return nil }
            let said = line[..<arrow.lowerBound].trimmingCharacters(in: .whitespaces)
            let written = line[arrow.upperBound...].trimmingCharacters(in: .whitespaces)
            guard !said.isEmpty, !written.isEmpty else { return nil }
            self.init(said: said, written: written)
        }

        /// The entry as a line of the plain-text format.
        public var line: String { "\(said) -> \(written)" }
    }

    public private(set) var entries: [Entry]

    public static let empty = WordList(entries: [])

    public init(entries: [Entry]) {
        // Later entries win when two lists say the same thing.
        var seen = Set<String>()
        self.entries = entries.reversed().filter { seen.insert($0.said).inserted }.reversed()
    }

    /// Reads the plain-text format. Lines that aren't entries are skipped.
    public init(parsing text: String) {
        self.init(entries: text.split(whereSeparator: \.isNewline).compactMap(Entry.init(line:)))
    }

    /// This list with `other`'s entries added. `other` wins where both say the same thing.
    public func adding(_ other: WordList) -> WordList {
        if entries.isEmpty { return other }
        if other.entries.isEmpty { return self }
        return WordList(entries: entries + other.entries)
    }

    /// Replaces said words in a transcript with how they're written. Matches
    /// whole words, ignoring case, and allows for how the speech model writes
    /// spoken spelling: "y m. l." for "y m l", "model. swift" for "model dot swift".
    public func spell(_ text: String) -> String {
        revise(text).text
    }

    /// `spell`, with a change (source `words`) for each span a list entry
    /// wrote. Rules never edit inside those spans, so the user's words win.
    public func revise(_ text: String) -> Revision {
        guard !entries.isEmpty else { return Revision(text) }
        let words = Self.words(in: text)
        guard !words.isEmpty else { return Revision(text) }
        // Longest first, so "app model dot swift" wins over "app model".
        func precedes(_ a: Entry, _ b: Entry) -> Bool {
            let left = a.said.count
            let right = b.said.count
            return left == right ? a.said < b.said : left > right
        }
        // Only sort phrases that could start here. A written period can stand for "dot".
        let starts = Set(words.map(\.text)).union(["dot"])
        let phrases = entries.map { (entry: $0, said: $0.said.split(separator: " ").map(String.init)) }
        let candidates = phrases.filter { starts.contains($0.said.first ?? "") }
            .sorted { precedes($0.entry, $1.entry) }

        // Said words a model wrote as one ("PyTest" for "py test", "GHPR" for "g h p r"):
        // only words with a capital inside, so English ("attest") is never read as code.
        let joined = Dictionary(
            phrases.lazy.filter { $0.said.count > 1 }.map { ($0.said.joined(), $0.entry) },
            uniquingKeysWith: { precedes($0, $1) ? $0 : $1 })

        var spans: [Range<Int>] = []
        var out = ""
        var copied = text.startIndex  // text before this is already in `out`
        var index = 0
        while index < words.count {
            let found =
                candidates.lazy.compactMap { candidate in
                    Self.match(candidate.said, written: candidate.entry.written, at: index, in: words, text: text)
                        .map { (candidate.entry, $0) }
                }.first ?? Self.joinedMatch(at: index, in: words, text: text, joined: joined)
            guard let (entry, match) = found, match.start >= copied else {
                index += 1
                continue
            }
            out += text[copied..<match.start]
            let start = out.utf16.count
            out += entry.written
            spans.append(start..<out.utf16.count)
            copied = match.end
            index = match.next
            // "agents. m. d. first": the dot after a spelled last letter is
            // part of the spelling, not the end of a sentence.
            if entry.said.split(separator: " ").last?.count == 1, text[copied...].hasPrefix(".") {
                let after = text[text.index(after: copied)...]
                if after.first?.isWhitespace == true, after.drop(while: \.isWhitespace).first?.isLowercase == true {
                    copied = after.startIndex
                }
            }
        }
        return Revision(out + text[copied...], changes: spans.map { Change(source: TextRules.spelling, range: $0) })
    }

    private struct Word {
        /// Lowercased.
        let text: String
        let range: Range<String.Index>
        /// Where the gap before this word starts: the end of the previous word.
        let gapStart: String.Index
    }

    private struct Match {
        let start: String.Index
        let end: String.Index
        /// The first word after the match.
        let next: Int
    }

    private static func words(in text: String) -> [Word] {
        var words: [Word] = []
        var gapStart = text.startIndex
        var index = text.startIndex
        while index < text.endIndex {
            guard isWordCharacter(text[index]) else {
                index = text.index(after: index)
                continue
            }
            let start = index
            while index < text.endIndex, isWordCharacter(text[index]) { index = text.index(after: index) }
            words.append(Word(text: text[start..<index].lowercased(), range: start..<index, gapStart: gapStart))
            gapStart = index
        }
        return words
    }

    private static func isWordCharacter(_ character: Character) -> Bool {
        character.isLetter || character.isNumber || character == "_" || character == "'"
    }

    /// Between spoken words: spaces, commas, hyphens, or a dot the model added.
    /// A dot then a space before a capital ("done. Go") ends a sentence.
    private static func isGap(_ gap: Substring, before word: Word, in text: String) -> Bool {
        guard !gap.isEmpty, gap.allSatisfy({ $0.isWhitespace || $0 == "," || $0 == "-" || $0 == "." }) else {
            return false
        }
        return !endsSentence(gap, before: word, in: text)
    }

    private static func endsSentence(_ gap: Substring, before word: Word, in text: String) -> Bool {
        gap.contains(".") && gap.last?.isWhitespace == true && text[word.range.lowerBound].isUppercase
    }

    /// Said words a model ran together: one word with a capital inside ("PyTest" for "py
    /// test", "GHPR" for "g h p r"), or a file name with nothing between its words
    /// ("appmodel.swift" for "app model dot swift"). A lone lowercase word is never taken,
    /// so English ("attest") isn't read as code. Not when it's already written the listed way.
    private static func joinedMatch(at index: Int, in words: [Word], text: String, joined: [String: Entry])
        -> (Entry, Match)?
    {
        // The word, then the words after it joined by a lone "." ("appmodel" "." "swift").
        var key = words[index].text
        var last = index
        var candidates: [(key: String, last: Int)] = [(key, last)]
        while last + 1 < words.count, text[words[last + 1].gapStart..<words[last + 1].range.lowerBound] == "." {
            last += 1
            key += "dot" + words[last].text
            candidates.append((key, last))
        }
        for (key, last) in candidates.reversed() {
            let range = words[index].range.lowerBound..<words[last].range.upperBound
            let written = text[range]
            if let entry = joined[key] {
                guard last > index || written.dropFirst().contains(where: \.isUppercase), written != entry.written
                else {
                    continue
                }
                return (entry, Match(start: range.lowerBound, end: range.upperBound, next: last + 1))
            }
            // A file name with the word before it run on: "OpenStatusView.swift",
            // "DebugkeyMonitor.swift". Split where a listed file name starts.
            guard last > index, let (prefix, entry) = gluedFile(key, in: words[index], text: text, joined: joined)
            else {
                continue
            }
            let entryOut = Entry(said: entry.said, written: prefix + " " + entry.written)
            return (entryOut, Match(start: range.lowerBound, end: range.upperBound, next: last + 1))
        }
        return nil
    }

    /// The word glued onto a listed file name at the start of `key`, as written, and that
    /// file's entry. The word must be three letters or more, and the longest file name wins.
    private static func gluedFile(_ key: String, in first: Word, text: String, joined: [String: Entry])
        -> (String, Entry)?
    {
        let original = text[first.range]
        guard first.text.count > 3 else { return nil }
        for cut in 3..<first.text.count {
            let rest = String(key.dropFirst(cut))
            guard let entry = joined[rest], entry.written.contains(".") else { continue }
            let prefix = original.prefix(cut)
            guard prefix.allSatisfy(\.isLetter) else { return nil }
            return (String(prefix), entry)
        }
        return nil
    }

    /// Whether `said` matches the transcript's words starting at word `first`.
    /// "dot" matches the word "dot" or a "." the model wrote between words.
    private static func match(_ said: [String], written: String, at first: Int, in words: [Word], text: String)
        -> Match?
    {
        var index = first
        var start: String.Index?
        var end: String.Index?
        var dotInGap = false  // a said "dot" was matched by the "." in the gap before `words[index]`
        for (position, saidWord) in said.enumerated() {
            guard index < words.count else { return nil }
            let word = words[index]
            let gap = text[word.gapStart..<word.range.lowerBound]
            let needsGap = position > 0 && !dotInGap
            if needsGap && !isGap(gap, before: word, in: text) { return nil }

            if saidWord == "dot" {
                if word.text == "dot" {
                    // A spoken dot joins a suffix to its stem, or starts a take ("dot env").
                    if position == 0, word.range.lowerBound != text.startIndex, !isGap(gap, before: word, in: text) {
                        return nil
                    }
                    start = start ?? word.gapStart
                    end = word.range.upperBound
                    index += 1
                    dotInGap = false
                } else if !dotInGap, let dot = gap.lastIndex(of: "."), !endsSentence(gap, before: word, in: text),
                    gap[gap.index(after: dot)...].allSatisfy(\.isWhitespace),
                    position == 0 || isGap(gap, before: word, in: text)
                {
                    // Keep anything before a written dot, as in "cat ~/.env".
                    start = start ?? dot
                    dotInGap = true
                } else {
                    return nil
                }
                continue
            }

            guard word.text == saidWord else { return nil }
            start = start ?? word.range.lowerBound
            end = word.range.upperBound
            index += 1
            dotInGap = false
        }
        guard var start, var end, !dotInGap else { return nil }
        // "_" joins the words either side: "api underscore key" → "api_key".
        // A name that only starts or ends with one (__init__) stands on its own.
        let joins = written.allSatisfy { $0 == "_" }
        if joins, first < words.count { start = min(start, words[first].gapStart) }
        if joins, index < words.count,
            text[end..<words[index].range.lowerBound].allSatisfy(\.isWhitespace)
        {
            end = words[index].range.lowerBound
        }
        return Match(start: start, end: end, next: index)
    }
}

extension WordList {
    /// Some starter phrases double as everyday English. Filter before the
    /// word checker hears them and before adding project or user spellings.
    public func filteringAmbiguousPhrases(in place: Place) -> WordList {
        guard place == .prose else { return self }
        return WordList(entries: entries.filter { !Self.codeOnly.contains($0.said) })
    }

    private static let codeOnly: Set<String> = [
        "use effect", "use state", "use ref", "use memo", "use callback", "use reducer", "use layout effect",
        "on click", "on key up", "on key down", "local host", "type script", "sendable", "swift data", "app kit",
        "pi test", "pie test", "cherry pick", "home brew", "homebrew", "cube control", "pipe line",
        "dot go", "dot lock", "dot log", "dot pi", "dot pie", "dot swift",
    ]

    /// Common developer words, shipped with Morse.
    public static let starter: WordList = {
        guard let url = Bundle.module.url(forResource: "starter-words", withExtension: "txt"),
            let text = try? String(contentsOf: url, encoding: .utf8)
        else { return .empty }
        return WordList(parsing: text)
    }()
}

/// Somewhere words come from. Read again on every dictation, so edits apply
/// to the next one without a restart.
public protocol WordSource: Sendable {
    func load() -> WordList
}

extension WordList: WordSource {
    public func load() -> WordList { self }
}

/// A word list kept in a plain text file the user edits.
public struct WordFile: WordSource {
    public let url: URL

    public init(url: URL) {
        self.url = url
    }

    /// `~/Library/Application Support/Morse/words.txt`.
    public static let standard = WordFile(
        url: URL.applicationSupportDirectory.appendingPathComponent("Morse/words.txt"))

    /// A missing or unreadable file is an empty list: dictation never fails over it.
    public func load() -> WordList {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return .empty }
        return WordList(parsing: text)
    }

    /// Writes a short how-to so the user has a file to open. Leaves an existing file alone.
    public func createIfMissing() throws {
        guard !FileManager.default.fileExists(atPath: url.path) else { return }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Self.template.write(to: url, atomically: true, encoding: .utf8)
    }

    static let template = """
        # Your words for Morse. One per line: how you say it, an arrow, how it's written.
        # Spell letters out with spaces ("g h"), and say "dot" for a dot.
        # Changes apply to your next dictation. Lines starting with "# " are notes.
        #
        # use effect -> useEffect
        # app model dot swift -> AppModel.swift

        """
}

/// Several sources read together. Later sources win where two say the same thing.
public struct WordSources: WordSource {
    public let sources: [any WordSource]

    public init(_ sources: [any WordSource]) {
        self.sources = sources
    }

    /// The starter list, then fixes learned in the popover, then the user's own
    /// file, which wins over both.
    public static let standard = WordSources([WordList.starter, user()])

    /// The user's words: learned fixes, then their word file. The file wins a clash,
    /// because it's what they wrote down on purpose.
    public static func user(words: WordFile = .standard, learned: LearnedWords = .standard) -> WordSources {
        WordSources([learned, words])
    }

    public func load() -> WordList {
        sources.reduce(WordList.empty) { $0.adding($1.load()) }
    }
}
