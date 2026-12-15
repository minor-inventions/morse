import Foundation
import Testing

@testable import MorseCore
@testable import MorseEval
@testable import MorsePipeline

private func prompt(_ id: String, expected: String = "Run just check.", codeWords: [String] = ["just check"])
    -> Prompt
{
    Prompt(id: id, say: expected.lowercased(), audio: nil, expected: expected, codeWords: codeWords)
}

private func scratchFolder() -> URL {
    FileManager.default.temporaryDirectory.appendingPathComponent("morse-recordings-\(UUID().uuidString)")
}

@Suite struct RecordingsTests {
    @Test("Recordings live in Morse's Application Support folder, outside the repo")
    func standardFolder() {
        let folder = Recordings.standard.folder.path
        #expect(folder.hasSuffix("/Library/Application Support/Morse/Recordings"))
    }

    @Test("A recorded clip goes through the same pipeline and scoring as the synthetic set")
    func recordedClipRunsThroughPipeline() async throws {
        let recordings = Recordings(folder: scratchFolder())
        defer { try? FileManager.default.removeItem(at: recordings.folder) }
        try recordings.save(testTone, for: prompt("just-check"))

        let set = try TestSet.load(recordings.listURL)
        let recorded = try #require(set.prompts.first)
        let clip = try Clip.read(try #require(set.clipURL(for: recorded, in: recordings.listURL)))
        #expect(clip.count == testTone.count)

        let pipeline = Pipeline(speech: FixedSpeech(text: "Run just check."))
        let dictation = try await pipeline.run(clip, context: Context(), mode: .dictate)
        #expect(dictation.outcome == .paste("Run just check."))
        #expect(Score.missingCodeWords(in: "Run just check.", codeWords: recorded.codeWords) == [])
    }

    @Test("Only prompts without a clip are left to record, so a session can stop and resume")
    func resume() throws {
        let recordings = Recordings(folder: scratchFolder())
        defer { try? FileManager.default.removeItem(at: recordings.folder) }
        let script = [prompt("a"), prompt("b"), prompt("c")]
        #expect(try recordings.toRecord(from: script).map(\.id) == ["a", "b", "c"])

        try recordings.save(testTone, for: script[1])
        #expect(try recordings.toRecord(from: script).map(\.id) == ["a", "c"])
    }

    @Test("Recording a prompt again replaces its clip instead of adding a second one")
    func redo() throws {
        let recordings = Recordings(folder: scratchFolder())
        defer { try? FileManager.default.removeItem(at: recordings.folder) }
        try recordings.save(testTone, for: prompt("a"))
        try recordings.save(testTone, for: prompt("b"))
        try recordings.save(Array(testTone.prefix(8_000)), for: prompt("a"))

        let set = try recordings.load()
        #expect(set.prompts.map(\.id) == ["a", "b"])
        let clip = try Clip.read(recordings.clipURL(for: "a"))
        #expect(clip.count == 8_000)
    }

    @Test("Recorded prompts keep the expected text and code words, and point at their clip instead of a voice")
    func listShape() throws {
        let recordings = Recordings(folder: scratchFolder())
        defer { try? FileManager.default.removeItem(at: recordings.folder) }
        try recordings.save(
            testTone, for: prompt("app-model", expected: "Open AppModel.swift.", codeWords: ["AppModel.swift"]))

        let saved = try #require(try recordings.load().prompts.first)
        #expect(saved.say == nil)
        #expect(saved.audio == "app-model.wav")
        #expect(saved.expected == "Open AppModel.swift.")
        #expect(saved.codeWords == ["AppModel.swift"])
    }

    @Test("A mis-press is too short, not a blocked mic; zeros mean macOS is blocking the mic; quiet isn't speech")
    func judgingATake() {
        #expect(Recordings.problem(with: []) == .tooQuietOrShort)
        #expect(Recordings.problem(with: Array(testTone.prefix(1_000))) == .tooQuietOrShort)
        #expect(Recordings.problem(with: Array(repeating: 0, count: 16_000)) == .micBlocked)
        #expect(Recordings.problem(with: Array(repeating: 0.0005, count: 16_000)) == .tooQuietOrShort)
        #expect(Recordings.problem(with: testTone) == nil)
    }

    @Test("No recordings yet means an empty list, not an error")
    func emptyAtFirst() throws {
        let recordings = Recordings(folder: scratchFolder())
        #expect(try recordings.load().prompts.isEmpty)
        #expect(!recordings.exists)
    }
}
