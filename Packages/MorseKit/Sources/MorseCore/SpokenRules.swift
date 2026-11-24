import Foundation

/// Flags and numbers said out loud: "dash dash release" → `--release`,
/// "port eighty eighty" → `port 8080`. Each needs a trigger plain English
/// doesn't produce, and when in doubt leaves the words as said.
enum SpokenRules {
    // MARK: Flags

    /// "dash dash release" → --release, "dash dash dry dash run" → --dry-run.
    static func longFlags(_ text: String) -> [Edit] {
        let name = #"(?!dash\b)[A-Za-z][A-Za-z0-9]*"#
        let pattern = #"(?i)\bdash[ ,-]+dash[ ,-]+("# + name + #")((?:[ -]+dash[ -]+"# + name + #")*)\b"#
        return TextRules.edits(pattern, in: text) { match in
            let more = match[2].split(whereSeparator: { $0 == " " || $0 == "-" }).map(String.init)
            let parts = ([match[1]] + more.filter { $0.lowercased() != "dash" }).map { $0.lowercased() }
            guard !notFlags.contains(parts[0]) else { return nil }
            return "--" + parts.joined(separator: "-")
        }
    }

    /// "dash m" → -m, "dash L A" → -la, "dash capital X" → -X. Only single
    /// letters (or a short run of capitals the model wrote for spelled
    /// letters), and only right after a lowercase word that could be a
    /// command or another flag: "commit dash m", not "a dash of salt",
    /// "Plan dash B" or "had to dash I think".
    static func shortFlags(_ text: String) -> [Edit] {
        let letter = #"(?:(?:capital|cap|uppercase) )?[A-Za-z]\.?(?![A-Za-z0-9_'])"#
        // Later letters: not "I", which is far more often the next sentence's "I".
        let more = #"(?: (?:(?:capital|cap|uppercase) )?(?!I\b)[A-Za-z]\.?(?![A-Za-z0-9_']))*"#
        let pattern = #"(?<= )\b[Dd]ash ((?:"# + letter + more + #")|[A-Z]{2,4}\b)"#
        return TextRules.edits(pattern, in: text) { match, before in
            let previous = TextRules.lastWord(before)
            // "commit dash a dash m": the word before the second is the first flag.
            let afterFlag = TextRules.lastWord(String(before.dropLast(previous.count + 1))).lowercased() == "dash"
            let command = previous.first?.isLowercase == true && previous.last?.isLetter == true
            guard afterFlag || (command && !notBeforeDash.contains(previous)) else { return nil }
            var letters = ""
            var capital = false
            for word in match[1].split(separator: " ") {
                if ["capital", "cap", "uppercase"].contains(word.lowercased()) {
                    capital = true
                    continue
                }
                let plain = word.filter(\.isLetter)
                letters += capital ? plain.uppercased() : plain.lowercased()
                capital = false
            }
            guard !letters.isEmpty else { return nil }
            return "-" + letters
        }
    }

    /// Lowercase words before "dash" that make it English: the noun, or the verb.
    private static let notBeforeDash: Set<String> = [
        "a", "an", "the", "mad", "quick", "little", "made", "em", "en", "one", "this", "that", "my", "final", "last",
        "to", "me", "and", "or", "but", "so", "then", "will", "would", "could", "should", "must", "can", "just",
        "i", "you", "we", "they", "he", "she", "it", "us", "them", "had", "have", "has", "plan", "of", "another",
    ]

    /// After "dash dash", words that mean it isn't a flag.
    private static let notFlags: Set<String> = ["and", "or", "the", "a", "to", "then", "so", "but"]

    // MARK: Numbers

    /// "port eighty eighty" → port 8080, "line forty two" → line 42,
    /// "version two point one" → version 2.1, "localhost colon five thousand"
    /// → localhost colon 5000 (the ports rule adds the colon). Only right
    /// after one of these words, so "in five minutes" stays as said.
    static func anchoredNumbers(_ text: String) -> [Edit] {
        let anchors = #"port|local ?host|line|pid|version|status|error|exit code|status code|error code|http"#
        let pattern =
            #"(?i)\b("# + anchors + #")((?: colon)?[: ]+)("# + Numbers.word + #"(?:[ -]+(?:"#
            + Numbers.word + #"|point|dot))*)\b"#
        return TextRules.edits(pattern, in: text) { match, before in
            let anchor = match[1].lowercased()
            // "drop me a line one of these days", "in line two at a time".
            if anchor == "line", ["a", "in"].contains(TextRules.lastWord(before).lowercased()) { return nil }
            let words = match[3].lowercased().split(whereSeparator: { $0 == " " || $0 == "-" }).map(String.init)
            let versions = match[1].lowercased() == "version"
            // A "point" outside a version, or at the end, isn't part of the number.
            var parts: [[String]] = [[]]
            var used = 0
            for word in words {
                if word == "point" || word == "dot" {
                    guard versions else { break }
                    parts.append([])
                } else {
                    parts[parts.count - 1].append(word)
                }
                used += 1
            }
            while parts.count > 1, parts.last!.isEmpty {
                parts.removeLast()
                used -= 1
            }
            let digits = parts.map(Numbers.digits)
            guard !digits.isEmpty, digits.allSatisfy({ $0 != nil }), let first = Int(digits[0]!) else { return nil }
            // Ports have two digits or more ("left port two days ago" isn't one),
            // and a bare error or status is a code ("the same error three times").
            if first < (Self.smallest[anchor] ?? 0) { return nil }
            let rest = words.dropFirst(used)
            guard rest.isEmpty else {
                // Only the leading run converts; keep the rest as written.
                let spoken = match[3].split(separator: " ", omittingEmptySubsequences: false)
                guard spoken.count == words.count else { return nil }
                return match[1] + match[2] + digits.map { $0! }.joined(separator: ".") + " "
                    + spoken.dropFirst(used).joined(separator: " ")
            }
            return match[1] + match[2] + digits.map { $0! }.joined(separator: ".")
        }
    }

    /// The smallest number each anchor takes. Others take any.
    private static let smallest: [String: Int] = [
        "port": 10, "localhost": 10, "local host": 10, "error": 100, "status": 100, "http": 100,
    ]

    /// "a four oh four" → a 404, "a five hundred error" → a 500 error. HTTP
    /// status codes said the way people say them, after a word that makes it
    /// a status ("returns", "got", "a") or before one ("error", "page").
    static func httpCodes(_ text: String) -> [Edit] {
        let ohForm =
            #"(one|two|three|four|five)[ -]+(oh|o|zero)[ -]+(zero|one|two|three|four|five|six|seven|eight|nine)"#
        let before =
            #"(?i)\b(a|an|return|returns|returned|returning|got|get|gets|getting|throw|throws|threw|http|status)[ ]+"#
            + ohForm + #"\b(?![ ]+(?:k|am|pm|a\.m\.|p\.m\.|o'clock)\b)"#
        var edits = TextRules.edits(before, in: text) { match in
            guard let code = Numbers.digits([match[2], match[3], match[4]].map { $0.lowercased() }) else { return nil }
            return match[1] + " " + code
        }
        let hundreds =
            #"(one|two|three|four|five) hundred(?:[ -]+(?:and[ -]+)?("# + Numbers.word + #"(?:[ -]+"#
            + Numbers.word + #")?))?"#
        // "a four oh four page", but not "a two hundred page report".
        let after =
            #"(?i)\b(?:"# + ohForm + #"(?= (?:error|response|status|page|code)\b)|"# + hundreds
            + #"(?= (?:error|response|status)\b))"#
        let taken = edits.map(\.range)
        edits += TextRules.edits(after, in: text) { match in
            let spoken = match[0].lowercased().split(whereSeparator: { $0 == " " || $0 == "-" }).map(String.init)
            guard let code = Numbers.digits(spoken.filter { $0 != "and" }), let value = Int(code),
                (100...599).contains(value)
            else { return nil }
            return code
        }.filter { edit in !taken.contains { $0.overlaps(edit.range) } }
        return edits
    }
}

/// Number words to digits.
enum Numbers {
    static let ones = ["zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine"]
    static let teens = [
        "ten", "eleven", "twelve", "thirteen", "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen",
    ]
    static let tens = ["", "", "twenty", "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety"]

    /// One number word, for patterns. "oh" and "o" are a zero inside a number.
    static let word: String = {
        let all = ones + teens + tens.filter { !$0.isEmpty } + ["hundred", "thousand", "oh", "o"]
        return "(?:" + all.sorted { $0.count > $1.count }.joined(separator: "|") + ")"
    }()

    /// The digits for spoken number words, or nil if they don't make one
    /// number. With "hundred" or "thousand" they're read as a whole ("five
    /// thousand" → 5000); without, as digits and pairs said in a row ("eighty
    /// eighty" → 8080, "five one seven three" → 5173, "four oh four" → 404).
    static func digits(_ words: [String]) -> String? {
        guard !words.isEmpty else { return nil }
        if words.contains("hundred") || words.contains("thousand") { return whole(words).map(String.init) }
        // "oh" is a zero only inside a number; "zero" only alone.
        if ["oh", "o"].contains(words[0]) || (words.count > 1 && words[0] == "zero") { return nil }
        var out = ""
        var index = 0
        while index < words.count {
            let word = words[index]
            if let ten = tens.firstIndex(of: word), ten >= 2 {
                if index + 1 < words.count, let one = ones.firstIndex(of: words[index + 1]), one > 0 {
                    out += "\(ten * 10 + one)"
                    index += 2
                    continue
                }
                out += "\(ten * 10)"
            } else if let teen = teens.firstIndex(of: word) {
                out += "\(10 + teen)"
            } else if let one = ones.firstIndex(of: word) {
                out += "\(one)"
            } else if word == "oh" || word == "o" {
                out += "0"
            } else {
                return nil
            }
            index += 1
        }
        return out
    }

    /// "five thousand" → 5000, "eight thousand eighty" → 8080, "two hundred" → 200.
    private static func whole(_ words: [String]) -> Int? {
        var total = 0
        var current = 0
        var sawThousand = false
        for word in words {
            if let one = ones.firstIndex(of: word), one > 0 {
                guard current % 10 == 0, current % 100 == 0 || current % 100 >= 20 else { return nil }
                current += one
            } else if let teen = teens.firstIndex(of: word) {
                guard current % 100 == 0 else { return nil }
                current += 10 + teen
            } else if let ten = tens.firstIndex(of: word), ten >= 2 {
                guard current % 100 == 0 else { return nil }
                current += ten * 10
            } else if word == "hundred" {
                guard current > 0, current < 10 else { return nil }
                current *= 100
            } else if word == "thousand" {
                guard current > 0, !sawThousand else { return nil }
                total = current * 1000
                current = 0
                sawThousand = true
            } else {
                return nil
            }
        }
        return total + current
    }
}
