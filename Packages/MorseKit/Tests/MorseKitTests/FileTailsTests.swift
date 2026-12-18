import MorseContext
import Testing

@testable import MorseDictation
@testable import MorseSpeech

private func files(_ files: String...) -> WordList { SpokenForms.words(files: files) }

// These cases share a full repository scan. Let one case at a time use a worker.
@Suite(.serialized) struct FileTailsTests {
    /// What Morse pasted when Savi said "app model dot swift" fast, from his history on
    /// 2026-12-08: in Terminal (in ~/morse) and in the Claude app's Code tab. Each is fed
    /// back in as heard, along with the spoken form the speech model most likely wrote.
    static let saviHeard = [
        // Terminal
        "AppModel docs work", "App model docs work", "App mode Swift",
        // Claude app
        "AppModal.swift", "App modal dot swift", "HopModal.swift", "Hop modal dot swift", "App modal dots web",
        "App model tox work", "App model that's what",
    ]

    @Test("Savi's fast \"app model dot swift\" is AppModel.swift, in a terminal and in the Claude app")
    func savi() async throws {
        for place in [Place.terminal, .aiChat] {
            for heard in Self.saviHeard {
                #expect(
                    try await written(heard, names: morseNames, in: place) == "AppModel.swift",
                    "\(place.rawValue): \(heard)")
            }
            #expect(
                try await written("open app model docs work now", names: morseNames, in: place)
                    == "open AppModel.swift now")
        }
    }

    @Test("Two of Savi's are left as heard: too little of the name was heard to be sure")
    func ambiguous() async throws {
        for place in [Place.terminal, .aiChat] {
            // "swift" is gone altogether; "the app model doc" is as likely as a file.
            #expect(try await written("App model dock", names: morseNames, in: place) == "AppModel dock")
            // "our" isn't "app" and "documents" isn't "dot swift": nothing heard right but a
            // blurred word in the middle, the same shape as "our modal choices".
            #expect(
                try await written("Our modal documents work", names: morseNames, in: place)
                    == "Our modal documents work")
        }
    }

    @Test("The tail must sound like the file's own extension, and the file must be there")
    func onlyRealExtensions() async throws {
        // No .swift file named AppModel: nothing to write.
        let json = files("AppModel.json")
        #expect(try await written("app model docs work", names: json, in: .terminal) == "AppModel docs work")
        #expect(try await written("app mode swift", names: files("Pipeline.swift"), in: .terminal) == "app mode swift")
        // The extension that's there: "dot jason" blurred into one word.
        #expect(
            try await written("open the package dot jason", names: files("package.json"), in: .terminal)
                == "open the package.json")
    }

    @Test(
        "A stem followed by something without the extension's sounds stays as it was",
        arguments: [
            "the app model that's fine", "the app model docs", "the app model dot", "app model, that's what I said",
            "the app model does work", "app model told us what",
        ])
    func notATail(sentence: String) async throws {
        let before = try await written(sentence, names: morseNames, nearMisses: false)
        #expect(try await written(sentence, names: morseNames) == before)
    }

    @Test("Two files sounding the same is a tie, and a tie leaves the words")
    func ties() async throws {
        let list = files("AppModel.swift", "AppMedal.swift")
        #expect(try await written("app modal dots web", names: list, in: .terminal) == "app modal dots web")
    }

    @Test("The user's words win: a tail a word list wrote is never taken")
    func userWordsWin() {
        let user = WordList(parsing: "docs work -> docs_work")
        let list = files("AppModel.swift")
        let spelled = WordList.starter.adding(list).adding(user).revise("app model docs work")
        #expect(NearMisses(names: list).apply(to: spelled, in: .terminal).text == "AppModel docs_work")
    }

    @Test(
        "How a tail sounds",
        arguments: [
            (["docs", "work"], true), (["dots", "web"], true), (["tox", "work"], true), (["that's", "what"], true),
            (["swift"], true), (["dock"], false), (["that's", "fine"], false), (["documents", "work"], false),
            (["does", "work"], false), (["told", "us"], false),
        ])
    func tail(words: [String], matches: Bool) {
        #expect((NearMisses.tailCost(words, ext: "swift") != nil) == matches)
    }
}
