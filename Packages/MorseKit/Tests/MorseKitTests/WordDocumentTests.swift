import Foundation
import Testing

@testable import MorseCore

@Suite struct WordDocumentTests {
    private func scratchFile(_ name: String = "words.txt") -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("morse-tests-\(UUID().uuidString)")
            .appendingPathComponent(name)
    }

    @Test("The editor sees the same words dictation does")
    func entriesMatchTheList() {
        let text = "# notes\nuse effect -> useEffect\nnot an entry\nUse  State → useState\nuse effect -> UseEffect\n"
        #expect(WordDocument(parsing: text).entries == WordList(parsing: text).entries)
    }

    @Test("Reading and writing back changes nothing")
    func roundTrips() {
        let text = "# My words\n#\n\nuse effect -> useEffect\nodd line kept\nUse  State → useState\n# old -> Old\n"
        #expect(WordDocument(parsing: text).text == text)
    }

    @Test("Adding a word keeps comments and other lines, and goes at the end")
    func addKeepsComments() throws {
        var document = WordDocument(parsing: "# My words\nodd line kept\nuse effect -> useEffect\n")
        try document.set(WordList.Entry(said: "fluid audio", written: "FluidAudio"))
        #expect(document.text == "# My words\nodd line kept\nuse effect -> useEffect\nfluid audio -> FluidAudio\n")
    }

    @Test("Adding to a file with no final newline still puts the word on its own line")
    func addWithoutNewline() throws {
        var document = WordDocument(parsing: "use effect -> useEffect")
        try document.set(WordList.Entry(said: "g h", written: "gh"))
        #expect(document.text == "use effect -> useEffect\ng h -> gh")
    }

    @Test("Editing a word changes its line in place")
    func editInPlace() throws {
        var document = WordDocument(parsing: "# top\nuse effect -> useEffect\n# bottom\n")
        try document.set(WordList.Entry(said: "use effects", written: "useEffect"), replacing: "use effect")
        #expect(document.text == "# top\nuse effects -> useEffect\n# bottom\n")
    }

    @Test("Saying a word that's already there replaces it instead of adding a second line")
    func noDuplicates() throws {
        var document = WordDocument(parsing: "use effect -> UseEffect\nx -> y\nuse effect -> useeffect\n")
        try document.set(WordList.Entry(said: "Use Effect", written: "useEffect"))
        #expect(document.text == "use effect -> useEffect\nx -> y\n")
    }

    @Test("Removing a word removes every line for it and nothing else")
    func remove() {
        var document = WordDocument(parsing: "# notes\nuse effect -> A\nx -> y\nUse Effect → B\n")
        document.remove(said: "use effect")
        #expect(document.text == "# notes\nx -> y\n")
        #expect(document.entries == [WordList.Entry(said: "x", written: "y")])
    }

    @Test(
        "Words that wouldn't read back the same are refused",
        arguments: [
            ("", "x"), ("x", ""), ("a -> b", "c"), ("a → b", "c"), ("# note", "x"), ("x", "two\nlines"),
        ])
    func refusesBadWords(said: String, written: String) {
        var document = WordDocument(parsing: "# keep\n")
        #expect(throws: WordDocument.Invalid.self) {
            try document.set(WordList.Entry(said: said, written: written))
        }
        #expect(document.text == "# keep\n")
    }

    @Test("Saving through the file keeps what the editor didn't touch")
    func fileUpdate() throws {
        let url = scratchFile()
        let file = WordFile(url: url)
        try file.createIfMissing()
        let before = try String(contentsOf: url, encoding: .utf8)

        try file.update { try $0.set(WordList.Entry(said: "fluid audio", written: "FluidAudio")) }

        let after = try String(contentsOf: url, encoding: .utf8)
        #expect(after == before + "fluid audio -> FluidAudio\n")
        #expect(file.load().spell("fluid audio") == "FluidAudio")
    }

    @Test("A missing file reads as an empty document")
    func missingFile() {
        #expect(WordFile(url: scratchFile()).document().entries.isEmpty)
    }

    @Test("Removing a learned word takes it out of learned.txt and leaves the rest")
    func removeLearned() throws {
        let url = scratchFile("learned.txt")
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try "# Fixes Morse learned\nfluid audio -> FluidAudio\nmorse -> Morse\n".write(
            to: url, atomically: true, encoding: .utf8)
        let learned = WordFile(url: url)

        try learned.update { $0.remove(said: "fluid audio") }

        #expect(try String(contentsOf: url, encoding: .utf8) == "# Fixes Morse learned\nmorse -> Morse\n")
        #expect(learned.load().entries == [WordList.Entry(said: "morse", written: "Morse")])
    }

    @Test("learned.txt sits next to words.txt")
    func learnedLocation() {
        #expect(WordFile.learned.url.lastPathComponent == "learned.txt")
        #expect(WordFile.learned.url.deletingLastPathComponent() == WordFile.standard.url.deletingLastPathComponent())
    }
}
