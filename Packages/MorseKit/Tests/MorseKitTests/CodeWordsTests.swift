import Foundation
import MorseCore
import Testing

@testable import MorseCodeWords

/// What the starter list, the rules and the code-words stage make of `text` in `place`,
/// in the order the pipeline runs them.
private func written(_ text: String, in place: Place = .terminal) -> String {
    let ruled = TextRules.standard.apply(to: WordList.starter.revise(text), in: place)
    return CodeWords.standard.apply(to: ruled, in: place).text
}

@Suite struct CodeWordsTests {
    @Test(
        "Words before a file extension become one file name, cased the way its language names files",
        arguments: [
            ("open app model dot swift and read it", "open AppModel.swift and read it"),
            ("open app model.swift and read the finish function.", "open AppModel.swift and read the finish function."),
            ("Add a test in core tests.swift.", "Add a test in CoreTests.swift."),
            ("change the mark in status view.swift", "change the mark in StatusView.swift"),
            ("move it to inserter dot swift", "move it to Inserter.swift"),
            ("edit main dot swift", "edit main.swift"),
            ("run test helpers dot py", "run test_helpers.py"),
            ("run test helpers dot pie", "run test_helpers.py"),
            ("open user card dot t s x", "open UserCard.tsx"),
            ("fix index dot tsx", "fix index.tsx"),
            ("edit project y m. l. not the Xcode project.", "edit project.yml not the Xcode project."),
            ("edit project dot Y M L", "edit project.yml"),
            ("read the readme dot md first", "read the README.md first"),
            ("fix the build in server. go", "fix the build in server.go"),
            ("open the config dot jason", "open the config.json"),
        ])
    func files(heard: String, expected: String) {
        #expect(written(heard) == expected)
    }

    @Test(
        "A said dot between two names is member access",
        arguments: [
            ("call recorder dot stop when the key comes up", "call recorder.stop when the key comes up"),
            ("call recorder. stop when the key comes up.", "call recorder.stop when the key comes up."),
            ("check audio dot loudness first", "check audio.loudness first"),
            (
                "Add a test for transcript. clean and core tests.swift.",
                "Add a test for transcript.clean and CoreTests.swift."
            ),
            ("log under fyi dot savi dot morse", "log under fyi.savi.morse"),
        ])
    func members(heard: String, expected: String) {
        #expect(written(heard) == expected)
    }

    @Test(
        "Words before a code noun become its name: types in Pascal case, functions and values in camel case",
        arguments: [
            ("make the speech to text protocol return a result", "make the SpeechToText protocol return a result"),
            ("rename the get user by id function", "rename the getUserById function"),
            ("rename the get user by I D function", "rename the getUserById function"),
            (
                "move the clipboard restore out of the inserter enum.",
                "move the clipboard restore out of the Inserter enum."
            ),
            ("the parakeet speech actor loads it", "the ParakeetSpeech actor loads it"),
            ("pass an on change prop to the input", "pass an onChange prop to the input"),
            ("add a fetch user function", "add a fetchUser function"),
            ("the URL session class", "the URLSession class"),
            ("the parse URL function", "the parseURL function"),
        ])
    func names(heard: String, expected: String) {
        #expect(written(heard) == expected)
    }

    @Test(
        "Paths, joined words and attributes said out loud",
        arguments: [
            ("Then go test dot slash dot dot dot.", "Then go test ./...."),
            ("run dot slash scripts slash build dot sh", "run ./scripts/build.sh"),
            ("look in src slash components", "look in src/components"),
            ("type slash review in Claude", "type /review in Claude"),
            ("set the content dash type header to JSON", "set the Content-Type header to JSON"),
            ("Mark it at published in the view model", "Mark it @Published in the view model"),
            ("hit it with curl -x post on localhost:5000", "hit it with curl -X POST on localhost:5000"),
        ])
    func spoken(heard: String, expected: String) {
        #expect(written(heard) == expected)
    }

    /// Ordinary sentences, said in a terminal, where code words are on. None may change.
    static let ordinary = [
        "Add a dash of salt and stir it for two minutes.",
        "I had to dash, I think I left the oven on.",
        "She made a mad dash to the airport and just caught the flight.",
        "Dot the i's and cross the t's before you send it.",
        "I want to underscore how much the team helped this year.",
        "Look on the bright side, at least nobody got hurt.",
        "We need to slash costs before the next quarter.",
        "The ship left port at eight in the morning.",
        "It works. Go ahead and merge it.",
        "The meeting is at 5 p.m. tomorrow.",
        "Take a look at published papers on the topic.",
        "It's a world class team with a great work ethic.",
        "Write a function that sorts the list and returns it.",
        "Is this a good helper function or should I split it?",
        "Can you explain what the main function does?",
        "The new class starts next week, so sign up soon.",
        "We talked about the security protocol for an hour.",
        "Call me at four oh five if the meeting runs late.",
        "Fix the type error and run the tests again.",
        "The build passed, so we can ship it today.",
        "I'll be there in five minutes, save me a seat.",
        "Our dog ran off. then he came back.",
        "Use the second one, it's faster and cleaner.",
        "This is the Xcode project, not the package.",
        "Push the branch and open a pull request.",
        "Run the tests and then commit the change.",
        "Make sure the and slash or case reads well.",
        "Add a data class to the model.",
        "My birthday party package arrived today.",
        "The graphical user interface looks dated.",
        "The class was cancelled because the teacher was sick.",
        "That was a really nice function last night.",
        "The government protocol says to wait an hour.",
        "Send me the dot points by Friday.",
        "Meet me at the corner of Fifth and Main.",
        "Call me when you get there. hope it goes well.",
        "Take the red pill. then we talk.",
        "It's a two-way street, so look both ways.",
        "The project is due on the first of March.",
        "We moved the meeting to Tuesday at noon.",
        "I ordered door dash tonight.",
        "She won the hundred meter dash yesterday.",
        "We bought a new dash cam for the car.",
        "She wore a polka dot dress.",
        "A red dot appeared on the screen.",
        "It failed. retry later.",
        "Connect the dots on the page.",
    ]

    @Test("Ordinary sentences come through unchanged in a terminal", arguments: ordinary)
    func ordinarySentences(sentence: String) {
        #expect(written(sentence) == sentence)
    }

    /// In a chat app people also write plain English about anything.
    static let chat =
        ordinary + [
            "The famous movie actor came to the wedding function.",
            "The beach house property went on sale.",
            "We need a wedding gift handler, someone to collect them all.",
            "Her best supporting actor speech was lovely.",
            "Thanks. great to hear it worked.",
            "A strong personality trait helps.",
            "Try the Pomodoro time management method.",
            "The Montreal climate protocol was signed.",
            "The bridge road closure starts Monday.",
            "We stayed at published rates.",
            "It went to binding arbitration, settled at binding arbitration.",
        ]

    @Test("Ordinary sentences come through unchanged in a chat app", arguments: chat)
    func chatSentences(sentence: String) {
        #expect(written(sentence, in: .aiChat) == sentence)
    }

    @Test("In a chat app only nouns that can't be English name what's before them")
    func chatNames() {
        #expect(written("make the user settings struct", in: .aiChat) == "make the UserSettings struct")
        #expect(written("make the speech to text protocol", in: .aiChat) == "make the speech to text protocol")
        #expect(written("rename the get user by id function", in: .aiChat) == "rename the get user by id function")
    }

    @Test("In prose apps the stage changes nothing")
    func prose() {
        let said = "open app model dot swift and the speech to text protocol"
        let spelled = WordList.starter.revise(said)
        #expect(CodeWords.standard.apply(to: spelled, in: .prose) == spelled)
    }

    @Test("Never writes inside what the word lists spelled")
    func protectsSpelling() {
        let spelled = WordList(parsing: "speech to text -> speech_to_text").revise("the speech to text protocol")
        let ruled = CodeWords.standard.apply(to: spelled, in: .terminal)
        #expect(ruled.text == "the speech_to_text protocol")
    }

    @Test("Changes name their rule, never the words")
    func changes() {
        let revision = CodeWords.standard.apply("open app model dot swift", in: .terminal)
        #expect(revision.counts == ["code-files": 1])
    }
}
