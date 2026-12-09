import Foundation

extension TextRules {
    /// Cohere Transcribe writes what it hears the way a style guide would: "2 minutes",
    /// "$420", "8%", "at 4.05". Morse's stages were built on Parakeet, which writes what was
    /// said ("two minutes"), and its rules turn said numbers into digits only where code needs
    /// them ("localhost three thousand" → localhost:3000). These put Cohere's numbers back
    /// the way they were said, before any other stage, so both engines paste the same text
    /// (docs/adr/0005-text-stages.md). Run in every place.
    public static let cohere = TextRules([
        TextRule(id: "cohere-money", places: Place.all, edits: CohereStyle.money),
        TextRule(id: "cohere-percent", places: Place.all, edits: CohereStyle.percent),
        TextRule(id: "cohere-minus", places: Place.all, edits: CohereStyle.minus),
        TextRule(id: "cohere-times", places: Place.all, edits: CohereStyle.times),
        TextRule(id: "cohere-numbers", places: Place.all, edits: CohereStyle.numbers),
        // Code places only: the later stages there turn these into code.
        TextRule(id: "cohere-headers", edits: CohereStyle.headers),
        TextRule(id: "cohere-flags", edits: CohereStyle.flags),
    ])
}

extension TextRules {
    /// Parakeet Ultra writes numbers the way Cohere does ("2 minutes", "8%"), so its English
    /// entry runs the same rules (docs/adr/0034-users-pick-speech-providers-with-their-own-keys.md).
    /// Ultra also joins spoken words with hyphens ("speech-to-text", "on-change") where Parakeet
    /// Clean writes them apart, which the code-words stage already writes as code
    /// (`SpeechToText`, `onChange`). In code places only, after Cohere's header rule.
    public static let ultra = TextRules(
        TextRules.cohere.rules + [TextRule(id: "ultra-hyphens", edits: CohereStyle.hyphenated)])
}

extension Place {
    public static let all = Set(Place.allCases)
}

enum CohereStyle {
    /// "$420" → "four hundred and twenty dollars". Whole dollars under a thousand only.
    static func money(_ text: String) -> [Edit] {
        TextRules.edits(#"(?<![\w$])\$(\d{1,3})(?:\.00)?(?![\w.,]?\d)"#, in: text) { match in
            guard let value = Int(match[1]) else { return nil }
            return words(value) + (value == 1 ? " dollar" : " dollars")
        }
    }

    /// "8%" → "eight percent".
    static func percent(_ text: String) -> [Edit] {
        TextRules.edits(#"(?<![\w.,-])(\d{1,3})%"#, in: text) { match in Int(match[1]).map { words($0) + " percent" } }
    }

    /// "-2 degrees" → "minus two degrees". Only before "degrees": elsewhere a dash and a
    /// number can be a flag ("head -5").
    static func minus(_ text: String) -> [Edit] {
        TextRules.edits(#"(?<![\w-])-(\d{1,3})(?= degrees?\b)"#, in: text) { match in
            Int(match[1]).map { "minus " + words($0) }
        }
    }

    /// "at 4.05" → "at four oh five", "by 10:30" → "by ten thirty". After a word that makes
    /// it a time, so "3.14" and "2.0" are left alone.
    static func times(_ text: String) -> [Edit] {
        let before = "at|by|until|till|before|after|around|from|to|since"
        return TextRules.edits(
            #"(?i)\b("# + before + #") (\d{1,2})[.:]([0-5]\d)(?![\w.:]?\d)(?! ?%)"#, in: text
        ) { match in
            guard let hour = Int(match[2]), (1...12).contains(hour), let minutes = Int(match[3]) else { return nil }
            let said =
                switch minutes {
                case 0: words(hour) + " o'clock"
                case 1..<10: words(hour) + " oh " + words(minutes)
                default: words(hour) + " " + words(minutes)
                }
            return match[1] + " " + said
        }
    }

    /// A number standing alone, under a thousand, as words: "20 minutes" → "twenty
    /// minutes", "a 404" → "a four oh four" (how a status code is said, which the
    /// http-codes rule turns back into 404 in code places). Left as digits: anything stuck
    /// to a letter or symbol (`gap-4`, `python3`, `v2`, `#12`), decimals and times,
    /// numbers with a leading zero, and a thousand or more (ports, years).
    static func numbers(_ text: String) -> [Edit] {
        TextRules.edits(#"(?<![\w.,:/#@$%+\-'])(\d{1,3})(?![\w%'])(?![.:,/\-]\d)"#, in: text) { match in
            let digits = match[1]
            guard let value = Int(digits), digits == String(value) else { return nil }
            return value >= 100 && value % 100 < 10 && value % 100 > 0
                ? words(value / 100) + " oh " + words(value % 100) : words(value)
        }
    }

    /// "the content-type header" → "the content dash type header", as Parakeet writes it,
    /// which the code-words stage writes as `Content-Type`.
    static func headers(_ text: String) -> [Edit] {
        TextRules.edits(#"(?<![\w-])([a-z][a-z0-9]*(?:-[a-z][a-z0-9]*)+)(?= headers?\b)"#, in: text) { match in
            match[1].replacingOccurrences(of: "-", with: " dash ")
        }
    }

    /// "docker compose up-d" → "docker compose up -d": a one-letter flag glued to the word
    /// before it.
    static func flags(_ text: String) -> [Edit] {
        TextRules.edits(#"\b([a-z]{2,})-([A-Za-z])(?![\w-])"#, in: text) { match in
            notFlags.contains(match[1]) ? nil : match[1] + " -" + match[2]
        }
    }

    /// "speech-to-text" → "speech to text": words of two letters or more joined by hyphens.
    /// A number or a single letter keeps its hyphen ("gap-4", "up -d" stay for later stages).
    static func hyphenated(_ text: String) -> [Edit] {
        TextRules.edits(#"(?<![\w-])([a-z][a-z]+(?:-[a-z][a-z]+)+)(?![\w-])"#, in: text) { match in
            match[1].replacingOccurrences(of: "-", with: " ")
        }
    }

    /// Words a single letter can hang off in English: "plan-B", "vitamin-D", "type-A".
    private static let notFlags: Set<String> = ["plan", "vitamin", "type", "grade", "class", "size", "side", "list"]

    /// 0...999 as said: "seven", "forty two", "five hundred", "four hundred and twenty".
    static func words(_ value: Int) -> String {
        if value < 10 { return Numbers.ones[value] }
        if value < 20 { return Numbers.teens[value - 10] }
        if value < 100 {
            let ten = Numbers.tens[value / 10]
            return value % 10 == 0 ? ten : ten + " " + Numbers.ones[value % 10]
        }
        let hundreds = Numbers.ones[value / 100] + " hundred"
        return value % 100 == 0 ? hundreds : hundreds + " and " + words(value % 100)
    }
}
