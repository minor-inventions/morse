import MorseText
import Testing

@testable import MorseContext
@testable import MorseDictation
@testable import MorseSpeech

/// What dictation does with an "um" the speech model wrote down.
@Suite struct DictatedUmsTests {
    private func pasted(
        _ said: String, in place: Place = .prose, language: String? = "en", words: WordList = .empty,
        mode: Mode = .dictate, edits: Bool = false
    ) async throws -> Outcome {
        try await Pipeline(speech: FixedSpeech(text: said, language: language), words: words).run(
            testTone, prepared: PreparedContext(Context(place: place)), mode: mode, allowInlineEdit: edits
        ).outcome
    }

    @Test("Ums go with cleanup off, in sentences and in chats", arguments: [Place.prose, .aiChat])
    func go(place: Place) async throws {
        let said = "Um, so we uh should move the review to Monday."
        #expect(try await pasted(said, in: place) == .paste("So we should move the review to Monday."))
        #expect(try await pasted("Um, sure.", in: place) == .paste("Sure."))
    }

    @Test("They stay where text can be code", arguments: [Place.terminal, .codeEditor])
    func stayInCode(place: Place) async throws {
        let said = "um so we uh should run the tests again"
        #expect(try await pasted(said, in: place) == .paste(said))
    }

    @Test("They stay in other languages, whatever the model listens for", arguments: ["en", "de", nil])
    func stayInOtherLanguages(language: String?) async throws {
        for said in [
            "Wir treffen uns um acht Uhr, um den Plan noch einmal zu besprechen.", "Treffen wir uns um acht?",
            "Eu preciso de um carro novo e de um lugar para ficar.",
        ] {
            #expect(try await pasted(said, language: language) == .paste(said))
        }
    }

    @Test("A model listening for another language never loses them")
    func staysWhenListeningForAnother() async throws {
        let said = "So we um should move the review to Monday morning."
        #expect(try await pasted(said, language: "de") == .paste(said))
        #expect(try await pasted(said, language: nil) == .paste("So we should move the review to Monday morning."))
    }

    @Test("Nothing is pasted for a take of only ums, but an answer stays")
    func onlyUms() async throws {
        #expect(try await pasted("Um.") == .skip(.noWords))
        #expect(try await pasted("Uh, um.") == .skip(.noWords))
        #expect(try await pasted("Hmm.") == .paste("Hmm."))
        #expect(try await pasted("Uh huh.") == .paste("Uh huh."))
        #expect(try await pasted("Um.", in: .terminal) == .paste("Um."))
    }

    @Test("A word the user listed stays")
    func listedWord() async throws {
        let words = WordList(entries: [.init(said: "erm", written: "ERM")])
        #expect(try await pasted("We, erm, should ask.", words: words) == .paste("We, ERM, should ask."))
        #expect(try await pasted("We, um, should ask.", words: words) == .paste("We, should ask."))
    }

    @Test("With only ums to fix, the cleanup model isn't asked")
    func notSentForCleanup() async throws {
        let cleanup = FakeCleanup(.success("Never asked."))
        let result = try await Pipeline(
            speech: FixedSpeech(text: "So we um should wait.", language: "en"), cleanup: cleanup
        ).run(testTone, context: Context(), mode: .clean)
        #expect(result.outcome == .paste("So we should wait."))
        #expect(result.cleanup == .notNeeded)
        #expect(await cleanup.sent == [])
    }

    @Test("Engines say which language they listen for")
    func languages() {
        #expect(UltraSpeech(base: FixedSpeech(text: ""), mode: .english).language == "en")
        #expect(UltraSpeech(base: FixedSpeech(text: "", language: "en"), mode: .multilingual).language == nil)
    }
}
