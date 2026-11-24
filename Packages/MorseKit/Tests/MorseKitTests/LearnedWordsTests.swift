import Foundation
import Testing

@testable import MorseCore

@Suite struct LearnedWordsTests {
    private func scratchFile() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("morse-tests-\(UUID().uuidString)")
            .appendingPathComponent("learned.txt")
    }

    @Test("A fix is saved to the file, and the next read spells it")
    func saves() throws {
        let url = scratchFile()
        let learned = LearnedWords(url: url)
        #expect(learned.load().entries.isEmpty)

        try learned.learn(heard: "mor", written: "Morse")
        #expect(learned.load().spell("open mor now") == "open Morse now")
        let text = try String(contentsOf: url, encoding: .utf8)
        #expect(text.contains("mor -> Morse\n"))
    }

    @Test("Fixing the same words again replaces the old fix, never adds a second line")
    func noDuplicates() throws {
        let url = scratchFile()
        let learned = LearnedWords(url: url)
        try learned.learn(heard: "mor", written: "Moore")
        try learned.learn(heard: "Mor", written: "Morse")
        try learned.learn(heard: "para keet", written: "Parakeet")
        #expect(
            learned.load().entries == [
                WordList.Entry(said: "mor", written: "Morse"),
                WordList.Entry(said: "para keet", written: "Parakeet"),
            ])
        let text = try String(contentsOf: url, encoding: .utf8)
        #expect(text.components(separatedBy: "mor ->").count == 2)
    }

    @Test(
        "What was clicked becomes plain lowercase said words",
        arguments: [
            ("Mor", "mor"),
            ("Mor se,", "mor se"),
            ("\"para keet.\"", "para keet"),
            ("  Fluid   Audio ", "fluid audio"),
        ])
    func saidFromClicked(clicked: String, said: String) throws {
        let learned = LearnedWords(url: scratchFile())
        try learned.learn(heard: clicked, written: "X")
        #expect(learned.load().entries.map(\.said) == [said])
    }

    @Test(
        "A fix that says nothing, or changes nothing, isn't saved",
        arguments: [("", "Morse"), ("mor", ""), ("...", "Morse"), ("Morse", "Morse")])
    func ignoresEmpty(heard: String, written: String) throws {
        let url = scratchFile()
        try LearnedWords(url: url).learn(heard: heard, written: written)
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    @Test("Forgetting a fix removes it")
    func forgets() throws {
        let learned = LearnedWords(url: scratchFile())
        try learned.learn(heard: "mor", written: "Morse")
        try learned.learn(heard: "para keet", written: "Parakeet")
        try learned.forget(heard: "Mor")
        #expect(learned.load().entries == [WordList.Entry(said: "para keet", written: "Parakeet")])
    }

    @Test("When the word file and a learned fix clash, the word file wins")
    func wordFileWins() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("morse-tests-\(UUID().uuidString)")
        let learned = LearnedWords(url: folder.appendingPathComponent("learned.txt"))
        let words = WordFile(url: folder.appendingPathComponent("words.txt"))
        try words.createIfMissing()
        try "mor -> MORSE\n".write(to: words.url, atomically: true, encoding: .utf8)
        try learned.learn(heard: "mor", written: "Morse")
        try learned.learn(heard: "para keet", written: "Parakeet")

        let list = WordSources.user(words: words, learned: learned).load()
        #expect(list.spell("mor and para keet") == "MORSE and Parakeet")
    }
}

@Suite struct ClickedWordsTests {
    @Test("The last dictation splits into words to click, keeping punctuation for show")
    func splits() {
        #expect(ClickedWords.split("Open mor se, now.") == ["Open", "mor", "se,", "now."])
        #expect(ClickedWords.split("  ").isEmpty)
    }

    @Test("Clicking one word, then another, picks the span between them, either way round")
    func spans() {
        let words = ["Open", "mor", "se,", "now."]
        #expect(ClickedWords.text(words, from: 1, to: 1) == "mor")
        #expect(ClickedWords.text(words, from: 1, to: 2) == "mor se,")
        #expect(ClickedWords.text(words, from: 2, to: 1) == "mor se,")
    }
}
