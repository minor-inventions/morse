import Foundation
import Testing

@testable import MorseEval

@Suite struct CodeWordTests {
    @Test("A code word counts only when it's spelled exactly")
    func exactSpelling() {
        let words = ["useEffect", "AppModel.swift"]
        #expect(Score.missingCodeWords(in: "Fix useEffect in AppModel.swift.", codeWords: words) == [])
        #expect(
            Score.missingCodeWords(in: "Fix use effect in app model dot swift.", codeWords: words)
                == ["useEffect", "AppModel.swift"])
        #expect(Score.missingCodeWords(in: "Fix UseEffect in AppModel.swift", codeWords: words) == ["useEffect"])
    }

    @Test("A code word inside a longer word doesn't count")
    func wholeWordsOnly() {
        #expect(Score.missingCodeWords(in: "Use the Logger here", codeWords: ["Log"]) == ["Log"])
        #expect(Score.missingCodeWords(in: "Use the Log, here", codeWords: ["Log"]) == [])
    }
}

@Suite struct WordErrorTests {
    @Test("Case and end punctuation don't count as mistakes")
    func ignoresCaseAndPunctuation() {
        let errors = Score.wordErrors(
            heard: "run just check, before you commit", expected: "Run just check before you commit.")
        #expect(errors == WordErrors(errors: 0, words: 6))
    }

    @Test("Wrong, missing and extra words each count once")
    func countsEdits() {
        // "useEffect" → "use effect": one wrong word, one extra.
        #expect(
            Score.wordErrors(heard: "Fix use effect now", expected: "Fix useEffect now")
                == WordErrors(errors: 2, words: 3))
        // One word dropped.
        #expect(Score.wordErrors(heard: "Fix now", expected: "Fix useEffect now") == WordErrors(errors: 1, words: 3))
        #expect(Score.wordErrors(heard: "", expected: "Fix it") == WordErrors(errors: 2, words: 2))
    }
}

@Suite struct ReportTests {
    @Test(
        "The summary counts prompts with every code word right, word accuracy, and speed of clips that reached the model"
    )
    func summary() {
        let clips = [
            ClipResult(id: "a", heard: "x", missing: [], errors: WordErrors(errors: 0, words: 10), milliseconds: 40),
            ClipResult(
                id: "b", heard: "x", missing: ["useEffect"], errors: WordErrors(errors: 2, words: 5), milliseconds: 90),
            ClipResult(id: "c", heard: "x", missing: [], errors: WordErrors(errors: 1, words: 5), milliseconds: 50),
            ClipResult(id: "d", heard: "x", missing: ["gh"], errors: WordErrors(errors: 0, words: 0), milliseconds: 30),
            ClipResult(id: "e", heard: "", missing: ["gh"], errors: WordErrors(errors: 0, words: 0), milliseconds: nil),
        ]
        let report = Report(clips: clips)
        #expect(report.allCodeWordsRight == 2)
        #expect(report.prompts == 5)
        #expect(report.skipped == 1)
        #expect(report.wordAccuracy == 0.85)  // 3 errors in 20 words
        #expect(report.medianMilliseconds == 45)
        #expect(report.worstMilliseconds == 90)
    }

    @Test("Rule fire counts add up across clips, most first")
    func fired() {
        let none = WordErrors(errors: 0, words: 1)
        let clips = [
            ClipResult(id: "a", heard: "x", missing: [], errors: none, milliseconds: 1, fired: ["ports": 1]),
            ClipResult(
                id: "b", heard: "x", missing: [], errors: none, milliseconds: 1, fired: ["flags": 2, "ports": 1],
                rulesMicroseconds: 80),
        ]
        #expect(Report(clips: clips).fired == ["ports": 2, "flags": 2])
        #expect(Report(clips: clips).firedSummary == "flags 2, ports 2")
        #expect(Report(clips: clips).worstRulesMicroseconds == 80)
        #expect(Report(clips: []).firedSummary == "none")
    }
}

@Suite struct TestSetTests {
    static let synthetic = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("evals/synthetic.json")

    @Test("The synthetic set has about 30 prompts, each spoken by a voice, with its code words in the expected text")
    func syntheticSetIsWellFormed() throws {
        let set = try TestSet.load(Self.synthetic)
        #expect((28...35).contains(set.prompts.count))
        #expect(set.voices.count >= 2)
        #expect(Set(set.prompts.map(\.id)).count == set.prompts.count)
        for prompt in set.prompts {
            #expect(prompt.say != nil, "\(prompt.id) has nothing to say")
            #expect(!prompt.codeWords.isEmpty, "\(prompt.id) has no code words")
            #expect(Score.missingCodeWords(in: prompt.expected, codeWords: prompt.codeWords) == [], "\(prompt.id)")
        }
    }

    @Test("Voices take turns reading the prompts")
    func voicesRotate() throws {
        let set = TestSet(name: "t", voices: ["A", "B"], prompts: [])
        #expect((0..<4).map(set.voice(for:)) == ["A", "B", "A", "B"])
    }
}
