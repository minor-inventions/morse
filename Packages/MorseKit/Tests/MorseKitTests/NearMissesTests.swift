import Foundation
import MorseContext
import MorseText
import Testing

@testable import MorseDictation
@testable import MorseSpeech

/// Names as a project scan or the screen gives them.
private func names(files: [String] = [], symbols: [String] = []) -> WordList {
    SpokenForms.words(files: files, symbols: symbols)
}

/// The Morse repository's own names, as the project scan finds them in a terminal at ~/morse.
let morseNames: WordList = {
    var scanner = ProjectScanner()
    scanner.timeLimit = .seconds(5)  // the whole repo, even on a busy Mac
    return scanner.scan(morseRepository).words
}()

/// The spelling stage's list and the matcher for Morse's names, built once.
private let morseList = WordList.starter.adding(morseNames)
private let morseMatcher = NearMisses(names: morseNames)

// Run the full-project cases one at a time so they do not occupy every test worker.
@Suite(.serialized) struct NearMissesTests {
    @Test("Savi's example: in ~/morse, \"app modal dot switch\" is AppModel.swift")
    func appModel() async throws {
        #expect(morseNames.entries.contains { $0.written == "AppModel.swift" })
        #expect(try await written("Open app modal.switch", names: morseNames) == "Open AppModel.swift")
        #expect(try await written("open app modal dot switch", names: morseNames) == "open AppModel.swift")
        #expect(
            try await written("open app model dot switch and read it", names: morseNames)
                == "open AppModel.swift and read it")
    }

    @Test(
        "A close miss of a real name is written as that name",
        arguments: [
            ("the parapet speech actor should load once", "the ParakeetSpeech actor should load once"),
            ("open the package dot just", "open the package.json"),
            ("check the recordar tests", "check the RecorderTests"),
            ("call recorder dot stop", "call recorder.stop"),
        ])
    func misses(heard: String, expected: String) async throws {
        let list = names(
            files: ["package.json", "RecorderTests.swift"],
            symbols: ["ParakeetSpeech", "Recorder", "recorder.stop"])
        #expect(try await written(heard, names: list) == expected)
    }

    @Test("Names that aren't there are never written")
    func onlyRealNames() async throws {
        // What #91 wrote, left as it was: the stage only writes names it was given.
        #expect(try await written("open app modal dot switch", names: .empty) == "open app modal.switch")
        let list = names(files: ["PillPanel.swift"])
        #expect(try await written("open app modal dot switch", names: list) == "open app modal.switch")
    }

    @Test(
        "One English word is never changed on its own, however close to a name",
        arguments: ["the model", "a modal", "flip the switch", "the recorder broke", "a swift reply"])
    func oneWord(sentence: String) async throws {
        let list = names(files: ["AppModel.swift", "Recorder.swift"], symbols: ["AppModel", "Recorder", "Model"])
        let before = try await written(sentence, names: list, nearMisses: false)
        #expect(try await written(sentence, names: list) == before)
    }

    @Test(
        "Every word missed is no match: at least one has to be heard right",
        arguments: ["the next rule", "a next rules engine", "the apt modal"])
    func needsAnAnchor(sentence: String) async throws {
        let list = names(symbols: ["TextRules", "AppModel"])
        #expect(try await written(sentence, names: list) == sentence)
    }

    @Test(
        "A plural or another ending is a different English word, not a mishearing",
        arguments: ["the recent dictation was wrong", "the speech models are big", "it was recorded fine"])
    func inflections(sentence: String) async throws {
        let list = names(symbols: ["RecentDictations", "SpeechModel", "RecorderFine"])
        let before = try await written(sentence, names: list, nearMisses: false)
        #expect(try await written(sentence, names: list) == before)
    }

    @Test("Two names that match equally well are a tie, and a tie leaves the words")
    func ties() async throws {
        let list = names(symbols: ["AppModel", "AppMedal"])
        #expect(try await written("the app modal", names: list) == "the app modal")
    }

    @Test("Never across a sentence end, a comma or a line")
    func oneRun() async throws {
        let list = names(symbols: ["AppModel"])
        #expect(
            try await written("I use that app. Modal windows annoy me.", names: list)
                == "I use that app. Modal windows annoy me."
        )
        #expect(try await written("the app, modal or not", names: list) == "the app, modal or not")
        #expect(try await written("the app\nmodal", names: list) == "the app\nmodal")
    }

    @Test("The user's words win: what a word list wrote is never matched again")
    func userWordsWin() {
        let user = WordList(parsing: "app modal -> app_modal")
        let list = names(symbols: ["AppModel"])
        let spelled = WordList.starter.adding(list).adding(user).revise("the app modal")
        #expect(NearMisses(names: list).apply(to: spelled, in: .terminal).text == "the app_modal")
    }

    @Test("Code words don't write inside a near miss afterwards")
    func protectedFromRules() async throws {
        // Without protection, code-members would turn the dot into member access again.
        let list = names(files: ["AppModel.swift"])
        #expect(try await written("open app modal. switch now", names: list) == "open AppModel.swift now")
    }

    @Test("In prose apps nothing is matched")
    func prose() {
        let list = names(files: ["AppModel.swift"])
        let spelled = Revision("open app modal dot switch")
        #expect(NearMisses(names: list).apply(to: spelled, in: .prose) == spelled)
    }

    @Test("Changes name their source, never the words")
    func changes() {
        let list = names(files: ["AppModel.swift"])
        let revision = NearMisses(names: list).apply(to: Revision("open app modal dot switch"), in: .terminal)
        #expect(revision.counts == [TextRules.nearMiss: 1])
    }

    // MARK: - Ordinary English, with Morse's real names

    /// Sentences with words a step from Morse's names: model and modal, switch and swift,
    /// Morris and Morse, record and recorder.
    private static let traps = [
        "The model looks modal on this screen.",
        "Flip the switch and the lights come on.",
        "Morris called about the app.",
        "That app model is old, buy the new one.",
        "Shift the meeting to Thursday.",
        "The speech was great, the model was too.",
        "Record the meeting so I can listen later.",
        "My recorder broke during the concert.",
        "Swiss cheese and sweet bread.",
        "The paper parakeet sat on the shelf.",
        "Text me the rules before the game.",
        "The pill panel at the clinic was helpful.",
        "We ran a key monitor test at the plant.",
        "Hold the trigger and let go slowly.",
        "Insert the card and wait for the beep.",
        "The status view from the roof is lovely.",
        "Our home view is the best on the street.",
        "Can you send me the words settings for the toast?",
        "The clean up crew arrives at nine.",
        "Check the audio levels before the show.",
        "The cleanup gate stays closed at night.",
        "Mark the place on the map.",
        "We set up the setup view for the launch party.",
        "The update feed for the cows is in the barn.",
        "Front app developers are hard to find.",
        "The project scanner at the airport was slow.",
        // Everyday words a fast "dot swift" can sound like.
        "That's what she said.", "The dock is open.", "Docs work fine.", "Put it in app mode.",
        "Dots web design is back.", "Our modal choices were limited.", "App mode is on.",
        "That's what I meant by docs.", "The app model of pricing is dead.", "Tox work starts Monday.",
    ]

    // Keep the full repository scan on one worker while other suites run.
    @Test("Ordinary sentences: near misses of Morse's names change nothing, in a terminal and a chat app")
    func ordinary() {
        for (place, sentences) in [
            (Place.terminal, CodeWordsTests.ordinary + Self.traps), (.aiChat, CodeWordsTests.chat + Self.traps),
        ] {
            for sentence in sentences {
                let spelled = morseList.revise(sentence)
                let matched = morseMatcher.apply(to: spelled, in: place).text
                #expect(matched == spelled.text, "\(place.rawValue): \(sentence)")
            }
        }
    }

    @Test(
        "Matching against a whole project's names is quick",
        .needsRealMac("a speed budget; held to real Macs like every other"))
    func speed() {
        let matcher = morseMatcher
        let sentence = "open app modal dot switch and check the parapet speech actor, then run the tests again"
        // Timed against a fixed piece of string work run right beside it, not a clock budget:
        // a busy, throttled or virtual Mac slows both alike. Measured December 2026: about
        // 0.6 of the reference on an M4 Pro, 3.6 ms a sentence alone and 11–27 ms in the full
        // suite at background priority, still 0.45–0.66. Under 3 allows the same headroom
        // the old 20 ms budget had, so a matcher several times slower still fails.
        let words = (0..<4000).map { "word\($0 * 7919 % 4000)" }
        func reference() -> Int { words.sorted().count + words.map { $0.uppercased() }.joined().count }
        _ = reference()
        _ = matcher.apply(to: Revision(sentence), in: .terminal)  // warm up: first use builds lookups
        let clock = ContinuousClock()
        let ratios = (0..<5).map { _ in
            let base = clock.measure { _ = reference() }
            let took = clock.measure { _ = matcher.apply(to: Revision(sentence), in: .terminal) }
            return took / base
        }
        #expect(ratios.min()! < 3, "matching took \(ratios.min()!)× the reference work")
    }
}
