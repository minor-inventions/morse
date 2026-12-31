import Foundation
import Testing

@testable import MorseCore
@testable import MorseEval

private let evals = morseRepository.appendingPathComponent("evals")

@Suite struct SittingTests {
    private let scratch = TestFolder()
    private var recordings: Recordings { Recordings(folder: scratch.url) }

    @Test("The dictation clips stay where `just eval --mine` reads them; the messy ones get their own folder")
    func folders() throws {
        let root = recordings
        let sitting = try Sitting.standard(evals: evals, recordings: root)
        try #require(sitting.parts.map(\.name) == ["synthetic", "messy"])
        #expect(sitting.parts[0].recordings.folder.path == root.folder.path)
        #expect(sitting.parts[1].recordings.folder.path == root.folder.appendingPathComponent("messy").path)
    }

    @Test("Every prompt in the sitting has its own id, so `--redo <id>` finds one clip")
    func uniqueIDs() throws {
        let sitting = try Sitting.standard(evals: evals, recordings: recordings)
        let ids = sitting.parts.flatMap { $0.prompts.map(\.id) }
        #expect(Set(ids).count == ids.count)
        let messy = try #require(sitting.parts.last?.prompts.first)
        #expect(sitting.find(messy.id)?.part.name == "messy")
        #expect(sitting.find("nope") == nil)
    }

    @Test("A recorded prompt keeps its cleanup label, and the list keeps the set's place")
    func savedFieldsSurvive() throws {
        var prompt = Prompt(
            id: "how-do-i", say: "How do I, um, get this in?", audio: nil,
            expected: "How do I get this in?",
            codeWords: [])
        prompt.cleanup = "clean"
        try recordings.save(testTone, for: prompt, place: "prose")

        let set = try recordings.load()
        #expect(set.place == "prose")
        let saved = try #require(set.prompts.first)
        #expect(saved.cleanup == "clean")
    }
}
