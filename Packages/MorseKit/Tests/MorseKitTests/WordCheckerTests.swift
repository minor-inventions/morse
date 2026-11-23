import Foundation
import Testing

@testable import MorseCore
@testable import MorseSpeech

@Suite struct WordCheckerTests {
    @Test("The word checker listens for real words, and leaves spelled letters and dots to the text step")
    func listensForWords() {
        let list = WordList(
            parsing: """
                parakeet speech -> ParakeetSpeech
                app model dot swift -> AppModel.swift
                g h p r create -> gh pr create
                dot t s x -> .tsx
                n p m -> npm
                """)
        #expect(ParakeetSpeech.boostTerms(for: list) == ["parakeet speech", "app model", "swift", "create"])
    }
}

@Suite struct WordCheckerSafetyTests {
    @Test("A word checker fix that loses a number is thrown away")
    func keepsNumbers() {
        #expect(
            !ParakeetSpeech.keepsNumbers(from: "kill the server on local host3000", in: "kill the server on local host")
        )
        #expect(ParakeetSpeech.keepsNumbers(from: "the parapet speech actor", in: "the parakeet speech actor"))
    }
}
