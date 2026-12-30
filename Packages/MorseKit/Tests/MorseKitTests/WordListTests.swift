import Foundation
import MorseText
import Testing

@testable import MorseCore
@testable import MorseDictation
@testable import MorseSpeech

@Suite struct WordListTests {
    @Test("A line says how a word is said and how it's written")
    func parsesEntries() {
        let list = WordList(parsing: "use effect -> useEffect\nat main actor → @MainActor\n")
        #expect(
            list.entries == [
                WordList.Entry(said: "use effect", written: "useEffect"),
                WordList.Entry(said: "at main actor", written: "@MainActor"),
            ])
    }

    @Test("Comments, blank lines and lines without an arrow are skipped")
    func skipsNoise() {
        let list = WordList(parsing: "# my words\n\n   \nnot an entry\n -> nothing said\nsaid only -> \n")
        #expect(list.entries.isEmpty)
    }

    @Test("A word starting with # is an entry, not a comment")
    func hashWords() {
        let list = WordList(parsing: "pound expect -> #expect")
        #expect(list.entries == [WordList.Entry(said: "pound expect", written: "#expect")])
    }

    @Test(
        "Said words are written the way the list says",
        arguments: [
            ("Refactor the use effect hook.", "Refactor the useEffect hook."),
            ("Refactor the Use Effect hook.", "Refactor the useEffect hook."),
            ("Refactor the use-effect hook.", "Refactor the useEffect hook."),
            ("use effect", "useEffect"),
            ("Mark it at main actor.", "Mark it @MainActor."),
            ("I use effective names.", "I use effective names."),
            ("abuse effect", "abuse effect"),
        ])
    func spells(heard: String, expected: String) {
        let list = WordList(parsing: "use effect -> useEffect\nat main actor -> @MainActor")
        #expect(list.spell(heard) == expected)
    }

    @Test(
        "Said words a model ran together are matched too, but never a plain English word",
        arguments: [
            ("Run PyTest on it.", "Run pytest on it."),
            ("Open it with GHPR create.", "Open it with gh pr create."),
            ("Open appmodel.swift now.", "Open AppModel.swift now."),
            ("Open AppModel.swift now.", "Open AppModel.swift now."),
            ("Open PillFilm.swift now.", "Open PillFilm.swift now."),
            ("I can attest to that.", "I can attest to that."),
            ("The appmodel is fine.", "The appmodel is fine."),
            ("OpenAppModel.swift now.", "Open AppModel.swift now."),
            ("DebugappModel.swift.", "Debug AppModel.swift."),
            ("Atappmodel.swift", "Atappmodel.swift"),
        ])
    func joined(heard: String, expected: String) {
        let list = WordList(
            parsing: """
                py test -> pytest
                g h p r -> gh pr
                app model dot swift -> AppModel.swift
                pill film dot swift -> PillFilm.swift
                pill film -> pill-film
                at test -> @Test
                app model -> AppModel
                """)
        #expect(list.spell(heard) == expected)
    }

    @Test("The longest match wins")
    func longestFirst() {
        let list = WordList(parsing: "app model -> AppModel\napp model dot swift -> AppModel.swift")
        #expect(list.spell("Open app model dot swift now.") == "Open AppModel.swift now.")
        #expect(list.spell("The app model is fine.") == "The AppModel is fine.")
        // The same letters can come from two spellings. Prefer the longest
        // phrase, breaking ties alphabetically, regardless of file order.
        let joined = WordList(parsing: "gh p r -> second\ng h pr -> first")
        #expect(joined.spell("GHPR") == "first")
        #expect(joined.adding(WordList(parsing: "g h p r -> longest")).spell("GHPR") == "longest")
    }

    @Test(
        "Spoken spelling comes out the way Parakeet writes it, and is still matched",
        arguments: [
            ("Open app model. swift and read it.", "Open AppModel.swift and read it."),
            ("read the read me and agents. m. d. first.", "read the read me and AGENTS.md first."),
            ("Fix the type error and index. t. s. x.", "Fix the type error and index.tsx."),
            ("edit project dot y m. l. not the x code project.", "edit project.yml not the Xcode project."),
            ("Push it with g. h. p. r. create.", "Push it with gh pr create."),
            ("Run py test on test underscore pipeline dot pi.", "Run pytest on test_pipeline.py."),
            ("Parse it with J S O N. parse now.", "Parse it with JSON.parse now."),
        ])
    func spokenSpelling(heard: String, expected: String) {
        let list = WordList.starter.adding(WordList(parsing: "app model -> AppModel\nunderscore -> _"))
        #expect(list.spell(heard) == expected)
    }

    @Test(
        "Everyday sentences are left alone",
        arguments: [
            "We're done. Go home.",
            "That's it. Swift is fine. Json too.",
            "I want to underscore the point.",
            "Check the class name and the status code.",
            "Look at test results.",
            "Read me the list. Go test it.",
            "Make the file smaller and use context from the file.",
            "Pick a cherry. Type a script. On change, call me.",
            "That's the main idea at state level.",
            "Look at available options and at published papers.",
            "The main actor in the film had a tail wind.",
        ])
    func everydayEnglish(text: String) {
        #expect(WordList.starter.spell(text) == text)
    }

    @Test("A later list wins when two say the same thing")
    func laterWins() {
        let starter = WordList(parsing: "x code -> Xcode")
        let mine = WordList(parsing: "x code -> xcode")
        #expect(starter.adding(mine).spell("Open x code.") == "Open xcode.")
    }

    @Test(
        "The starter list spells everyday developer words",
        arguments: [
            ("Run Git status and then Git diff.", "Run git status and then git diff."),
            ("Git cherry pick that commit.", "git cherry-pick that commit."),
            ("Install it with brew install xcode gen.", "Install it with brew install xcodegen."),
            ("Use kube control to list the pods.", "Use kubectl to list the pods."),
            ("Bump the version in package dot json.", "Bump the version in package.json."),
            ("Add the docker file and delete node modules.", "Add the Dockerfile and delete node_modules."),
            ("Keep it in an at state object.", "Keep it in an @StateObject."),
            ("Put it in dunder init dot p y.", "Put it in __init__.py."),
            ("Rewrite it in type script with swift u i later.", "Rewrite it in TypeScript with SwiftUI later."),
            ("Pin it in requirements dot t x t.", "Pin it in requirements.txt."),
            ("Call the a p i from the c l i.", "Call the API from the CLI."),
            ("Read the readme dot m d first.", "Read the README.md first."),
        ])
    func starterWords(heard: String, expected: String) {
        #expect(WordList.starter.spell(heard) == expected)
    }

    @Test("Correct a misheard git command only in code and respect explicit spellings")
    func gitDiff() {
        let code = WordList.starter.filteringAmbiguousPhrases(in: .terminal)
        #expect(code.spell("Show Git div now.") == "Show git diff now.")
        #expect(code.spell("Git divide") == "Git divide")
        #expect(WordList.starter.filteringAmbiguousPhrases(in: .prose).spell("Git div") == "Git div")
        #expect(code.adding(WordList(parsing: "git div -> git div")).spell("git div") == "git div")
    }

    @Test("The starter list fits in the word checker on its own")
    func starterFits() {
        #expect(ParakeetSpeech.boostTerms(for: WordList.starter).count <= ParakeetSpeech.mostBoostTerms)
    }

    @Test("The starter list ships with Morse")
    func starter() {
        #expect(WordList.starter.spell("Add a use state hook.") == "Add a useState hook.")
    }
}

@Suite struct WordFileTests {
    private let scratch = TestFolder()
    private var file: WordFile { UserWords(folder: scratch.url).words }

    @Test("A missing file is an empty list")
    func missing() {
        #expect(file.load().entries.isEmpty)
    }

    @Test("Editing the file changes the next read")
    func rereads() throws {
        try file.createIfMissing()
        #expect(file.load().entries.isEmpty)

        try "fluid audio -> FluidAudio\n".write(to: file.url, atomically: true, encoding: .utf8)
        #expect(file.load().spell("fluid audio") == "FluidAudio")
    }

    @Test("Creating the file never overwrites one that's there")
    func keepsExisting() throws {
        try file.createIfMissing()
        try "fluid audio -> FluidAudio\n".write(to: file.url, atomically: true, encoding: .utf8)
        try file.createIfMissing()
        #expect(file.load().entries.count == 1)
    }
}
