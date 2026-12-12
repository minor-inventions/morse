import Foundation
import MorsePipeline
import MorseSpeech
import Testing

@testable import MorseCore

@Suite struct LearnedWordsTests {
    private func scratchFile() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("morse-tests-\(UUID().uuidString)")
            .appendingPathComponent("learned.txt")
    }

    @Test("An explicit literal fix protects spoken initials from the code rule on the next take")
    func literalInitials() async throws {
        struct Speech: SpeechToText {
            let name = "Scripted"
            func transcribe(_ samples: [Float]) async -> String { "Review the p r" }
        }

        let learned = LearnedWords(url: scratchFile())
        let folder = learned.url.deletingLastPathComponent()
        defer { try? FileManager.default.removeItem(at: folder) }
        let words = WordFile(url: folder.appendingPathComponent("words.txt"))
        let pipeline = Pipeline(
            speech: Speech(), starter: .starter, words: WordSources.user(words: words, learned: learned))
        let samples = [Float](repeating: 0.1, count: Audio.shortest)
        let context = Context(place: .terminal)
        let first = try await pipeline.run(samples, context: context, mode: .dictate)
        #expect(first.outcome == .paste("Review the PR"))

        let preview = learned.vocabulary(words: words)
        #expect(preview.fix(heard: "p r", written: "p r", replacing: "p r.") == .unchanged)
        let fix = preview.fix(heard: "p r", written: "p r", replacing: "PR")
        #expect(fix == .spelling(.init(said: "p r", written: "p r")))
        #expect(try learned.learn(heard: "p r", written: "p r", words: words, replacing: "PR") == fix)
        #expect(learned.load().entries.map(\.line) == ["p r -> p r"])
        let replay = try await pipeline.run(samples, context: context, mode: .dictate)
        #expect(replay.outcome == .paste("Review the p r"))
        #expect(try learned.learn(heard: "p r", written: "p r", words: words, replacing: "PR") == .unchanged)

        try words.update { try $0.add(.init(said: "p r", written: "PullRequest")) }
        #expect(
            try learned.learn(heard: "p r", written: "p r", words: words, replacing: "PR") == .overridden("PullRequest")
        )
        let explicit = try await pipeline.run(samples, context: context, mode: .dictate)
        #expect(explicit.outcome == .paste("Review the PullRequest"))
    }

    @Test("Picking a known spelling keeps its code punctuation in the editor")
    func preserveKnownSpelling() {
        let list = WordList(parsing: "pound expect -> #expect")
        let pick = list.correction(for: "#expect,")
        #expect(pick.said == "pound expect")
        #expect(pick.written == "#expect")
    }

    @Test("Trying a phrase uses the saved lists in order and changes no file")
    func tryPhrase() throws {
        let learned = LearnedWords(url: scratchFile())
        let words = WordFile(url: learned.url.deletingLastPathComponent().appendingPathComponent("words.txt"))
        try learned.learn(heard: "para keet", written: "Parakeet")
        try learned.learn(heard: "mor se", written: "Morse")
        try words.update { try $0.add(.init(said: "mor se", written: "MORSE")) }
        let files = [learned.url, words.url]
        let before = try files.map { try Data(contentsOf: $0) }
        let vocabulary = learned.vocabulary(words: words)
        #expect(vocabulary.list.spell("Try mor se, para keet and use state.") == "Try MORSE, Parakeet and useState.")
        #expect(try files.map { try Data(contentsOf: $0) } == before)
    }

    @Test("Saving a fix never replaces an unreadable list")
    func unreadableFile() throws {
        let learned = LearnedWords(url: scratchFile())
        try FileManager.default.createDirectory(
            at: learned.url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let unreadable = Data([0xFF, 0xFF])
        try unreadable.write(to: learned.url)
        #expect(throws: (any Error).self) { try learned.learn(heard: "mor se", written: "Morse") }
        #expect(try Data(contentsOf: learned.url) == unreadable)
    }

    @Test(
        "Never confirm a fix that cannot replay or would add a second line",
        arguments: [("red/blue", "Pair"), ("red", "Red\rblue -> Wrong"), ("...", "Word")])
    func cannotReplay(heard: String, written: String) throws {
        let learned = LearnedWords(url: scratchFile())
        let result = try learned.learn(heard: heard, written: written)
        #expect(result == .invalid)
        #expect(!FileManager.default.fileExists(atPath: learned.url.path))
    }

    @Test("Preview is read-only and a word file edit before Return wins")
    func changedWhileEditing() throws {
        let learned = LearnedWords(url: scratchFile())
        let words = WordFile(url: learned.url.deletingLastPathComponent().appendingPathComponent("words.txt"))
        let preview = learned.vocabulary(words: words)
        let said = try #require(preview.list.correction(for: "useState").said)
        #expect(
            preview.fix(heard: said, written: "use state") == .spelling(.init(said: "use state", written: "use state")))
        #expect(!FileManager.default.fileExists(atPath: learned.url.path))
        try words.update { try $0.add(.init(said: "use state", written: "StateHook")) }
        let result = try learned.learn(heard: said, written: "use state", words: words)
        #expect(result == .overridden("StateHook"))
        #expect(!FileManager.default.fileExists(atPath: learned.url.path))
        #expect(learned.vocabulary(words: words).list.spell("use state") == "StateHook")
    }

    @Test("Suggest only an unambiguous spoken phrase from the effective list")
    func suggestPhrase() {
        let list = WordList.starter.adding(WordList(parsing: "new hook -> useState"))
        #expect(WordList.starter.correction(for: "useState,").said == "use state")
        #expect(list.correction(for: "useState").said == nil)
        let changed = list.adding(WordList(parsing: "use state -> otherHook"))
        #expect(changed.correction(for: "useState").said == "new hook")
        #expect(changed.correction(for: "Mor se,").said == "Mor se")
    }

    @Test("Keeping the spoken words can override a starter spelling")
    func keepSpokenWords() throws {
        let learned = LearnedWords(url: scratchFile())
        let phrase = "Do you use state funds for this?"
        let words = WordFile(url: learned.url.deletingLastPathComponent().appendingPathComponent("words.txt"))
        let vocabulary = learned.vocabulary(words: words)
        let pasted = vocabulary.list.spell(phrase)
        #expect(pasted == "Do you useState funds for this?")
        let picked = ClickedWords.split(pasted)[2]
        let said = try #require(vocabulary.list.correction(for: picked).said)
        let result = try learned.learn(heard: said, written: "use state", words: words)
        #expect(result == .spelling(.init(said: "use state", written: "use state")))

        let user = WordSources.user(words: words, learned: learned)
        let list = WordList.starter.adding(user.load())
        #expect(list.spell(phrase) == phrase)
        #expect(list.revise(phrase).changes == [Change(source: TextRules.spelling, range: 7..<16)])
        let project = WordList(parsing: "use state -> UseState")
        #expect(WordList.starter.adding(project).adding(user.load()).spell(phrase) == phrase)
        #expect(try learned.learn(heard: said, written: "use state", words: words) == .unchanged)
        #expect(list.spell("Do you use statements for this?") == "Do you use statements for this?")
        #expect(learned.load().entries.map(\.line) == ["use state -> use state"])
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
