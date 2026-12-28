import MorseSpeech

/// How people say code names out loud, so a project's names can go in a word
/// list: `AppModel.swift` is said "app model dot swift", `api_key` is said
/// "api underscore key" or "api key", `URLSession` "url session" or "u r l session".
public enum SpokenForms {
    /// Names with more parts than this are hard to say the same way twice.
    static let mostParts = 5
    static let longestName = 40
    /// One-word type names shorter than this are mostly everyday words
    /// ("Audio", "Mode"): capitalizing them in every sentence costs more than it helps.
    static let shortestOneWordType = 6
    /// Spoken forms per name, so one oddly built name can't flood the list.
    static let mostVariants = 4

    /// A word list from a project's names. `symbols` may be compound ("Transcript.clean").
    public static func words(files: [String] = [], folders: [String] = [], symbols: [String] = []) -> WordList {
        var entries: [WordList.Entry] = []
        for name in folders { entries += self.entries(for: name, oneWord: false) }
        for name in symbols where name.count <= longestName {
            let pieces = name.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
            if pieces.count > 1 {
                entries += joined(pieces.map(saidForms), with: "dot").map { .init(said: $0, written: name) }
            } else {
                let typeLike = name.first?.isUppercase == true && name.count >= shortestOneWordType
                entries += self.entries(for: name, oneWord: typeLike)
            }
        }
        for name in files { entries += fileEntries(name) }
        return WordList(entries: entries.filter(isWorthListing))
    }

    /// "AppModel.swift": "app model dot swift", and the stem "app model" → `AppModel`.
    static func fileEntries(_ name: String) -> [WordList.Entry] {
        guard name.count <= longestName else { return [] }
        if name.hasPrefix(".") {
            let rest = String(name.dropFirst())
            return saidForms(rest).map { .init(said: "dot " + $0, written: name) }
        }
        guard let dot = name.lastIndex(of: "."), dot != name.startIndex else {
            return entries(for: name, oneWord: false)
        }
        let stem = String(name[..<dot])
        let ext = String(name[name.index(after: dot)...])
        let stems = saidForms(stem)
        guard !stems.isEmpty, !ext.isEmpty else { return [] }
        let exts = extensionForms(ext)
        var full = joined([stems, exts], with: "dot")
        // The speech model often drops a "dot" before spelled letters: "project y m l".
        if let spelled = exts.first(where: { $0.split(separator: " ").allSatisfy { $0.count == 1 } && $0.count > 1 }) {
            full.append(stems[0] + " " + spelled)
        }
        return full.map { .init(said: $0, written: name) } + entries(for: stem, oneWord: false)
    }

    /// A single name. One-part names ("Inserter") are only listed when `oneWord`.
    private static func entries(for name: String, oneWord: Bool) -> [WordList.Entry] {
        guard name.count <= longestName else { return [] }
        let parts = parts(of: name)
        guard parts.count > 1 || oneWord else { return [] }
        return saidForms(name).map { .init(said: $0, written: name) }
    }

    /// Every way to say `name`, at most `mostVariants`. Empty if it can't be said.
    static func saidForms(_ name: String) -> [String] {
        // "api_key": "api underscore key" first, then "api key".
        let segments = name.split(separator: "_", omittingEmptySubsequences: true).map(String.init)
        guard !segments.isEmpty else { return [] }
        let partsBySegment = segments.map { parts(of: $0) }
        guard partsBySegment.reduce(0, { $0 + $1.count }) <= mostParts else { return [] }
        let segmentForms = partsBySegment.map { combinations($0.map(partForms)) }
        var forms = joined(segmentForms, with: "underscore")
        if segments.count > 1 { forms += joined(segmentForms, with: nil) }
        return Array(unique(forms).prefix(mostVariants))
    }

    /// "URLSession" → ["URL", "Session"]; "sha256Digest" → ["sha", "256", "Digest"];
    /// "use-effect" → ["use", "effect"].
    static func parts(of name: String) -> [String] {
        var parts: [String] = []
        var current = ""
        let characters = Array(name)
        for (index, character) in characters.enumerated() {
            guard character.isLetter || character.isNumber else {
                if !current.isEmpty { parts.append(current) }
                current = ""
                continue
            }
            if let last = current.last {
                let next = index + 1 < characters.count ? characters[index + 1] : nil
                let lowerToUpper = last.isLowercase && character.isUppercase
                // The end of a run of capitals: "URLSession" splits before "Session".
                let acronymEnd = last.isUppercase && character.isUppercase && next?.isLowercase == true
                let letterDigit = last.isLetter != character.isLetter
                if lowerToUpper || acronymEnd || letterDigit {
                    parts.append(current)
                    current = ""
                }
            }
            current.append(character)
        }
        if !current.isEmpty { parts.append(current) }
        return parts
    }

    /// How one part is said: "Model" → "model"; short capitals "URL" → "url" or "u r l".
    private static func partForms(_ part: String) -> [String] {
        let lower = part.lowercased()
        let isAcronym = part.count >= 2 && part.count <= 5 && part.allSatisfy { $0.isUppercase }
        guard isAcronym else { return [lower] }
        return [lower, lower.map(String.init).joined(separator: " ")]
    }

    /// File extensions people spell ("m d") or say as a word ("swift").
    static func extensionForms(_ ext: String) -> [String] {
        let lower = ext.lowercased()
        if let known = extensions[lower] { return known }
        guard lower.allSatisfy(\.isLetter) else { return saidForms(ext) }
        let spelled = lower.map(String.init).joined(separator: " ")
        return lower.count <= 3 ? [spelled] : [lower]
    }

    private static let extensions: [String: [String]] = [
        "swift": ["swift"], "yml": ["y m l", "yaml"], "yaml": ["yaml"], "json": ["json", "jason"],
        "py": ["p y", "pie"], "go": ["go"], "rb": ["r b", "ruby"], "txt": ["t x t", "text"],
        "toml": ["toml"], "lock": ["lock"], "java": ["java"], "html": ["h t m l", "html"],
        "kt": ["k t", "kotlin"], "cpp": ["c p p", "cpp"], "vue": ["vue", "v u e"],
    ]

    /// Only the first few prefixes can contribute to the first variants. Still
    /// visit every list: an empty one invalidates even a full set of prefixes.
    private static func combinations(_ lists: [[String]]) -> [String] {
        var forms = [""]
        for options in lists {
            guard !options.isEmpty else { return [] }
            var next: [String] = []
            prefixes: for prefix in forms {
                for option in options {
                    next.append(prefix.isEmpty ? option : prefix + " " + option)
                    if next.count == mostVariants { break prefixes }
                }
            }
            forms = next
        }
        return forms.filter { !$0.isEmpty }
    }

    /// Like `combinations`, with a spoken separator ("dot", "underscore") between lists.
    private static func joined(_ lists: [[String]], with separator: String?) -> [String] {
        let separated = lists.enumerated().map { index, list in
            index == 0 || separator == nil ? list : list.map { separator! + " " + $0 }
        }
        return combinations(separated)
    }

    private static func unique(_ forms: [String]) -> [String] {
        var seen = Set<String>()
        return forms.filter { seen.insert($0).inserted }
    }

    /// Entries that would change nothing ("stop" → `stop`) are left out.
    private static func isWorthListing(_ entry: WordList.Entry) -> Bool {
        !entry.said.isEmpty && entry.said != entry.written
    }
}
