import Foundation
import MorseText
import Testing

@testable import MorseCore
@testable import MorseSpeech

@Suite struct WordCheckerTests {
    @Test(
        "The word checker listens for entries said as plain words, and leaves spelled letters and dots to the text step"
    )
    func listensForWords() {
        let list = WordList(
            parsing: """
                parakeet speech -> ParakeetSpeech
                app model dot swift -> AppModel.swift
                g h p r create -> gh pr create
                dot t s x -> .tsx
                n p m -> npm
                """)
        #expect(ParakeetSpeech.boostTerms(for: list) == ["parakeet speech"])
    }

    @Test(
        "The word checker can fix a near miss without replacing a number, dictionary name or listed file",
        arguments: [
            ("email Jordan Blake today", "email Jordan Lake today", false),
            ("email jordan blake today", "email jordan lake today", false),
            ("email Jordan Blake twice", "email jordan blake twice", true),
            ("email Jordan Blake about CoreTests.swift", "email Jordan Blake about Notes.txt", false),
            ("email Jordan Blake about parapet speech", "email Jordan Blake about parakeet speech", true),
            ("email Jordan Blake and Jordan Blake", "email Jordan Blake and Jordan Lake", false),
            ("email Jordan Blake and Jordan Lake", "email Jordan Lake and Jordan Blake", false),
            ("email Jordan Blake and Jordan take", "email Jordan Blake and Jordan Lake", true),
            ("email Jordan take today", "email Jordan Blake today", true),
            ("email Jordan Blakely today", "email Jordan Lake today", true),
            ("email Zoë Park today", "email Zoe Clark today", false),
            ("kill the server on local host3000", "kill the server on local host", false),
            ("the parapet speech actor", "the parakeet speech actor", true),
            ("run core tests dot swift", "run recorder tests dot swift", false),
            ("run CoreTests.swift", "run recorder tests dot swift", false),
            ("run core tests dot swift", "run CoreTests.swift", true),
            ("run CoreTests.swift then core tests dot swift", "run CoreTests.swift", false),
            ("run CoreTests.swift", "run CoreTests.swift.old", false),
            ("run Tests/CoreTests.swift.", "run Tests/More+CoreTests.swift.", false),
            ("move core tests dot swift", "more core tests dot swift", false),
            ("open More CoreTests.swift", "open core tests dot swift", false),
            ("run CoreTests.swift then core tests dot swift", "run More CoreTests.swift then CoreTests.swift", false),
            (
                "open core tests dot swift then More CoreTests.swift",
                "open CoreTests.swift then more core tests dot swift", true
            ),
            ("read Important Notes.txt", "read Notes.txt", false),
            ("read Notes.txt", "read Important Notes.txt", false),
            ("edit CoreTests.swift after parapet speech", "edit CoreTests.swift after parakeet speech", true),
            ("run list dot swift", "run word list dot swift", false),
            ("move café dot js then café dot js", "move café dot js then foo dot js", false),
            ("move café dot js then list dot swift", "move list dot swift then café dot js", false),
            ("edit café dot js after parapet speech", "edit café dot js after parakeet speech", true),
            ("edit café.js after parapet speech", "edit café.js after parakeet speech", true),
            ("use parapet speech dot swift", "use parakeet speech dot swift", true),
        ])
    func keepsMatches(heard: String, proposed: String, allowed: Bool) {
        let words = WordList(
            parsing: """
                jordan blake -> Jordan Blake
                jordan lake -> Jordan Lake
                zoë park -> Zoë Park
                core tests dot swift -> CoreTests.swift
                more core tests dot swift -> More CoreTests.swift
                recorder tests dot swift -> RecorderTests.swift
                list dot swift -> List.swift
                word list dot swift -> WordList.swift
                café dot js -> Café.js
                dot swift -> .swift
                speech -> Speech
                parakeet speech -> ParakeetSpeech
                parakeet speech dot swift -> ParakeetSpeech.swift
                text file -> Important Notes.txt
                notes dot txt -> Notes.txt
                """)
        #expect(ParakeetSpeech.keepsMatches(from: heard, in: proposed, words: words) == allowed)
    }
}
