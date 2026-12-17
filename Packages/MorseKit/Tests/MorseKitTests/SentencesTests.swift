import Testing

@testable import MorseVoice

/// Streaming to speech: the first sentence is ready as soon as it's whole.
@Suite struct SentencesTests {
    /// Feeds `pieces` one at a time, as a model streams them, and collects every sentence.
    private func split(_ pieces: [String]) -> [String] {
        var cutter = Sentences()
        var out: [String] = []
        for piece in pieces { out += cutter.add(piece) }
        if let rest = cutter.finish() { out.append(rest) }
        return out
    }

    @Test("A sentence is ready the moment the next one starts, before the answer ends")
    func firstSentenceEarly() {
        var cutter = Sentences()
        #expect(cutter.add("Large language models predict").isEmpty)
        #expect(cutter.add(" the next word.").isEmpty)  // could still be "word.s" or the end
        #expect(cutter.add(" They learn") == ["Large language models predict the next word."])
        #expect(cutter.add(" from text!") == [])
        #expect(cutter.finish() == "They learn from text!")
    }

    @Test("Pieces split anywhere, even mid-word, give the same sentences")
    func tokenBoundaries() {
        let text = "It's a web page. It lists three prices? Yes, the cheapest is $3.50 a month."
        let whole = split([text])
        let byCharacter = split(text.map(String.init))
        #expect(whole == ["It's a web page.", "It lists three prices?", "Yes, the cheapest is $3.50 a month."])
        #expect(byCharacter == whole)
    }

    @Test("Decimals, initials and short abbreviations don't end a sentence")
    func notEnds() {
        #expect(
            split(["Version 2.5 shipped in the U.S. today, e.g. on the Mac. Mr. Smith said so."])
                == ["Version 2.5 shipped in the U.S. today, e.g. on the Mac.", "Mr. Smith said so."])
    }

    @Test("Closing quotes and brackets stay with their sentence")
    func closers() {
        #expect(
            split(["He said \"stop.\" Then he left (quietly.) The end"]) == [
                "He said \"stop.\"", "Then he left (quietly.)", "The end",
            ])
    }

    @Test("A line break ends a sentence, so a list from a chatty model is said item by item")
    func newlines() {
        #expect(split(["First, open Settings\nThen pick Keys\n"]) == ["First, open Settings", "Then pick Keys"])
    }

    @Test("A run-on sentence is cut at a comma, so the voice never waits for a ramble to end")
    func runOn() {
        let clause = "and then the model reads the whole page from the top"
        let text = Array(repeating: clause, count: 8).joined(separator: ", ")
        var cutter = Sentences()
        let early = cutter.add(text)
        #expect(!early.isEmpty)
        #expect(early.allSatisfy { $0.count <= Sentences.longest })
        #expect(early[0].hasSuffix(","))
    }

    @Test("Markdown, bullets and links aren't read out")
    func speakable() {
        #expect(Speakable.text("**Bold** and `code` and _soft_") == "Bold and code and soft")
        #expect(Speakable.text("- Open the [docs](https://example.com/x) first") == "Open the docs first")
        #expect(Speakable.text("## Summary") == "Summary")
        #expect(Speakable.text("See https://example.com/a?b=c for more.") == "See a link for more.")
        #expect(Speakable.text("2. Then save") == "Then save")
        #expect(Speakable.text("It costs 3 * 4 dollars") == "It costs 3 * 4 dollars")
    }
}

// The answer's first piece is spoken early.

@Suite struct FirstClauseTests {
    @Test("The first piece ends at the first comma after five words; the rest are whole sentences")
    func firstClause() {
        var cutter = Sentences(firstClause: true)
        let text =
            "Large language models predict the next word, one piece at a time, from patterns. They don't look facts up, ever. "
        var pieces: [String] = []
        for character in text { pieces += cutter.add(String(character)) }
        #expect(
            pieces == [
                "Large language models predict the next word,", "one piece at a time, from patterns.",
                "They don't look facts up, ever.",
            ])
    }

    @Test("A comma too early (\"Sure, …\") or inside a number doesn't cut it")
    func tooEarly() {
        var cutter = Sentences(firstClause: true)
        var pieces: [String] = []
        for character in "Sure, it costs about 1,500 dollars a year. " { pieces += cutter.add(String(character)) }
        #expect(pieces == ["Sure, it costs about 1,500 dollars a year."])
    }

    @Test("Off, the first sentence waits for its end as before")
    func off() {
        var cutter = Sentences()
        var pieces: [String] = []
        for character in "Large language models predict the next word, one piece at a time. " {
            pieces += cutter.add(String(character))
        }
        #expect(pieces == ["Large language models predict the next word, one piece at a time."])
    }
}
