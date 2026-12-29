import MorseText
import Testing

@Suite struct TextRevisionTests {
    @Test("Spelling survives cleanup and keeps its UTF-16 range after a leading emoji")
    func codeSpelling() {
        let text = Transcript.clean(" [BLANK_AUDIO] 👋  open app model dot swift ")
        let words = WordList(parsing: "app model dot swift -> AppModel.swift")
        let result = words.revise(text)
        #expect(result.text == "👋 open AppModel.swift")
        #expect(result.changes == [Change(source: "words", range: 8..<22)])
    }

    @Test("An edit records its source and the span it wrote; earlier spans move with the text")
    func spansMove() {
        var revision = Revision("abc def")
        revision.apply([Edit(range: 4..<7, replacement: "DEF")], as: "first")
        revision.apply([Edit(range: 0..<0, replacement: ">> ")], as: "second")
        #expect(revision.text == ">> abc DEF")
        #expect(revision.changes == [Change(source: "first", range: 7..<10), Change(source: "second", range: 0..<3)])
        #expect(revision.counts == ["first": 1, "second": 1])
    }

    @Test("Edits are trimmed to what changes, and never write inside a protected span")
    func protectedSpans() {
        let list = WordList(parsing: "local host -> localhost")
        var revision = list.revise("open local host 3000 now")
        #expect(revision.text == "open localhost 3000 now")
        #expect(revision.changes == [Change(source: "words", range: 5..<14)])
        // Writes only the ":", which is outside "localhost", so it's kept.
        let applied = revision.apply(
            [Edit(range: 5..<19, replacement: "localhost:3000")], as: "ports", protecting: ["words"])
        #expect(applied == 1)
        #expect(revision.text == "open localhost:3000 now")
        #expect(revision.changes.last == Change(source: "ports", range: 14..<15))
        // Rewriting "localhost" itself isn't.
        let refused = revision.apply(
            [Edit(range: 5..<14, replacement: "LOCALHOST")], as: "shout", protecting: ["words"])
        #expect(refused == 0)
        #expect(revision.text == "open localhost:3000 now")
    }
}
