import MorseTextCore

extension TextRules {
    /// Cohere Transcribe writes what it hears the way a style guide would: "2 minutes",
    /// "$420", "8%", "at 4.05". Morse's stages were built on Parakeet, which writes what was
    /// said ("two minutes"), and its rules turn said numbers into digits only where code needs
    /// them ("localhost three thousand" → localhost:3000). These put Cohere's numbers back
    /// the way they were said, before any other stage, so both engines paste the same text.
    /// Run in every place.
    public static let cohere = TextRules([
        TextRule(id: "cohere-money", places: Place.all, edits: CohereStyle.money.edits),
        TextRule(id: "cohere-percent", places: Place.all, edits: CohereStyle.percent.edits),
        TextRule(id: "cohere-minus", places: Place.all, edits: CohereStyle.minus.edits),
        TextRule(id: "cohere-times", places: Place.all, edits: CohereStyle.times.edits),
        TextRule(id: "cohere-numbers", places: Place.all, edits: CohereStyle.numbers.edits),
        // Code places only: the later stages there turn these into code.
        TextRule(id: "cohere-headers", edits: CohereStyle.headers.edits),
        TextRule(id: "cohere-flags", edits: CohereStyle.flags.edits),
    ])
}

extension TextRules {
    /// Parakeet Ultra writes numbers the way Cohere does ("2 minutes", "8%"), so its English
    /// entry runs the same rules.
    /// Ultra also joins spoken words with hyphens ("speech-to-text", "on-change") where Parakeet
    /// Clean writes them apart, which the code-words stage already writes as code
    /// (`SpeechToText`, `onChange`). In code places only, after Cohere's header rule.
    public static let ultra = TextRules(
        TextRules.cohere.rules + [TextRule(id: "ultra-hyphens", edits: CohereStyle.hyphens.edits)])
}

extension Place {
    public static let all = Set(Place.allCases)
}

/// Ways a speech model writes what it heard, put back the way it was said. In the order of the
/// core's `Style`, which says what each one does.
enum CohereStyle: UInt32 {
    case money, percent, minus, times, numbers, headers, flags, hyphens

    @Sendable func edits(_ text: String) -> [Edit] {
        var result = Core.with(text) { bytes, size in
            Core.result("style", room: size + 256) { morse_text_style(rawValue, bytes, size, $0, $1) }
        }
        return result?.list { Edit(range: $0.span(), replacement: $0.string()) } ?? []
    }
}
