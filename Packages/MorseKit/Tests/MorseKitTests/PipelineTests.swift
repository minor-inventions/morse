import Foundation
import Testing

@testable import MorseContext
@testable import MorseCore
@testable import MorsePipeline
@testable import MorseSpeech

/// Stands in for the speech model. Records whether it was asked, so a test
/// can show that silence never reaches a model.
private actor FakeSpeech: SpeechToText {
    nonisolated let name = "Fake"
    private let reply: String
    private(set) var heardAnything = false
    /// The word list the model was given to listen for.
    private(set) var listenedFor: WordList?

    init(reply: String) { self.reply = reply }

    func transcribe(_ samples: [Float]) async throws -> String {
        heardAnything = true
        return reply
    }

    func transcribe(_ samples: [Float], words: WordList) async throws -> String {
        listenedFor = words
        return try await transcribe(samples)
    }
}

private struct Broken: Error {}

private actor BrokenSpeech: SpeechToText {
    nonisolated let name = "Broken"
    func transcribe(_ samples: [Float]) async throws -> String { throw Broken() }
}

/// One second of a quiet tone: loud enough to count as speech.
private let speech = (0..<16_000).map { Float(sin(Double($0) / 10)) * 0.1 }

@Suite struct PipelineTests {
    @Test("Speech comes back as text to paste")
    func pastesWhatWasSaid() async throws {
        let pipeline = Pipeline(speech: FakeSpeech(reply: "Run just check."))
        let result = try await pipeline.run(speech, context: Context(), mode: .dictate)
        #expect(result.outcome == .paste("Run just check."))
        #expect(result.took != nil)
    }

    @Test("A blocked microphone (exact zeros) is reported, and never reaches the model")
    func blockedMic() async throws {
        let model = FakeSpeech(reply: "You")
        let result = try await Pipeline(speech: model).run(
            Array(repeating: 0, count: 16_000), context: Context(), mode: .dictate)
        #expect(result.outcome == .skip(.micBlocked))
        #expect(result.took == nil)
        #expect(await model.heardAnything == false)
    }

    @Test(
        "Silence and mis-presses never reach the model",
        arguments: ["quiet room", "a tap, not speech"])
    func silence(clip: String) async throws {
        let samples =
            clip == "quiet room" ? Array(repeating: Float(0.0005), count: 16_000) : Array(speech.prefix(1_000))
        let model = FakeSpeech(reply: "You")
        let result = try await Pipeline(speech: model).run(samples, context: Context(), mode: .dictate)
        #expect(result.outcome == .skip(.silence))
        #expect(await model.heardAnything == false)
    }

    @Test(
        "A press too short to hold any audio is too short, not a blocked mic",
        arguments: [0, 800])
    func tooShortIsNotBlocked(count: Int) async throws {
        let model = FakeSpeech(reply: "You")
        let result = try await Pipeline(speech: model).run(
            Array(repeating: 0, count: count), context: Context(), mode: .dictate)
        #expect(result.outcome == .skip(.silence))
        #expect(await !model.heardAnything)
    }

    @Test("When the model hears no words, there's nothing to paste")
    func noWords() async throws {
        let result = try await Pipeline(speech: FakeSpeech(reply: "")).run(
            speech, context: Context(), mode: .dictate)
        #expect(result.outcome == .skip(.noWords))
    }

    @Test("Saying 'use effect' pastes useEffect when it's in the word list")
    func spellsListedWords() async throws {
        let words = WordList(parsing: "use effect -> useEffect")
        let model = FakeSpeech(reply: "Refactor the use effect hook.")
        let result = try await Pipeline(speech: model, words: words).run(speech, context: Context(), mode: .dictate)
        #expect(result.outcome == .paste("Refactor the useEffect hook."))
        #expect(await model.listenedFor == words)
    }

    @Test("Rules run after the word list, in code places: ports, underscores")
    func spellsPatterns() async throws {
        let words = WordList(parsing: "dot p y -> .py\ndot pie -> .py")
        let model = FakeSpeech(reply: "Run test underscore pipeline dot pie on local host3000.")
        let result = try await Pipeline(speech: model, words: words).run(
            speech, context: Context(place: .terminal), mode: .dictate)
        #expect(result.outcome == .paste("Run test_pipeline.py on localhost:3000."))
        // Sources and spans only: ".py" from the list, then the "_" and the ":".
        #expect(result.changes.map(\.source) == ["words", "ports", "underscores"])
        #expect(result.changes.map(\.range) == [17..<20, 29..<34, 8..<9])
    }

    @Test("In prose apps, and apps Morse doesn't know, rules leave the text as said")
    func noRulesInProse() async throws {
        let model = FakeSpeech(reply: "Run test underscore pipeline on local host3000.")
        for context in [Context(), Context(frontApp: FrontApp(name: "Notes", bundleID: "com.apple.Notes"))] {
            let result = try await Pipeline(speech: model).run(speech, context: context, mode: .dictate)
            #expect(result.outcome == .paste("Run test underscore pipeline on local host3000."))
            #expect(result.changes.isEmpty)
        }
    }

    @Test("The user's words beat rules: a rule never rewrites what the list wrote")
    func userWordsWin() async throws {
        // Without the list, the underscore rule would make this test_pipeline.
        let words = WordList(parsing: "test underscore pipeline -> test underscore pipeline")
        let model = FakeSpeech(reply: "Say test underscore pipeline here.")
        let result = try await Pipeline(speech: model, words: words).run(
            speech, context: Context(place: .terminal), mode: .dictate)
        #expect(result.outcome == .paste("Say test underscore pipeline here."))
    }

    @Test("Editing the word file changes the next dictation, no restart")
    func rereadsWordFile() async throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("morse-tests-\(UUID().uuidString)/words.txt")
        let file = WordFile(url: url)
        try file.createIfMissing()
        let pipeline = Pipeline(speech: FakeSpeech(reply: "fluid audio downloads it"), words: file)

        let before = try await pipeline.run(speech, context: Context(), mode: .dictate)
        #expect(before.outcome == .paste("fluid audio downloads it"))

        try "fluid audio -> FluidAudio\n".write(to: url, atomically: true, encoding: .utf8)
        let after = try await pipeline.run(speech, context: Context(), mode: .dictate)
        #expect(after.outcome == .paste("FluidAudio downloads it"))
    }

    @Test("Prepared project names work across pipelines, with the latest user words")
    func preparedProjectNames() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("morse-tests-\(UUID().uuidString)")
        let file = WordFile(url: folder.appendingPathComponent("words.txt"))
        try file.createIfMissing()
        defer { try? FileManager.default.removeItem(at: folder) }
        let project = WordList(parsing: "app model dot swift -> AppModel.swift")
        let context = Context(place: .terminal, words: project)
        let model = FakeSpeech(reply: "open app modal dot switch in fluid audio")
        let prepared = await Pipeline(speech: model, words: file).prepare(context)

        try file.update { try $0.set(WordList.Entry(said: "fluid audio", written: "FluidAudio")) }
        let pipeline = Pipeline(speech: model, words: file)
        let ready = try await pipeline.run(speech, prepared: prepared, mode: .dictate)
        let ordinary = try await pipeline.run(speech, context: context, mode: .dictate)
        #expect(ready.outcome == .paste("open AppModel.swift in FluidAudio"))
        #expect(ready.outcome == ordinary.outcome)
        #expect(ready.changes == ordinary.changes)
        #expect(ready.changes.contains { $0.source == TextRules.nearMiss })
    }

    @Test("A context lookup timeout keeps the place and user words without late project names")
    func contextTimeout() async throws {
        let project = WordList(parsing: "app model dot swift -> AppModel.swift")
        let words = WordList(parsing: "fluid audio -> FluidAudio")
        let model = FakeSpeech(reply: "open app modal dot switch in fluid audio on local host3000")
        let pipeline = Pipeline(speech: model, words: words)
        let lookup = Task {
            try? await Task.sleep(for: .seconds(5))
            return await pipeline.prepare(Context(place: .terminal, words: project))
        }
        defer { lookup.cancel() }
        let ready = await Context.ready(lookup, within: .milliseconds(20))
        #expect(ready == nil)

        let fallback = ready ?? PreparedContext(Context(place: .terminal))
        let result = try await pipeline.run(speech, prepared: fallback, mode: .dictate)
        #expect(result.outcome == .paste("open app modal.switch in FluidAudio on localhost:3000"))
        #expect(await model.listenedFor == words)
    }

    @Test("A word added or removed in Settings changes the next dictation")
    func settingsEditsApply() async throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("morse-tests-\(UUID().uuidString)/words.txt")
        let file = WordFile(url: url)
        try file.createIfMissing()
        let pipeline = Pipeline(speech: FakeSpeech(reply: "fluid audio downloads it"), words: file)

        try file.update { try $0.set(WordList.Entry(said: "fluid audio", written: "FluidAudio")) }
        let added = try await pipeline.run(speech, context: Context(), mode: .dictate)
        #expect(added.outcome == .paste("FluidAudio downloads it"))

        try file.update { $0.remove(said: "fluid audio") }
        let removed = try await pipeline.run(speech, context: Context(), mode: .dictate)
        #expect(removed.outcome == .paste("fluid audio downloads it"))
    }

    @Test("A model failure reaches the caller")
    func modelFails() async {
        await #expect(throws: Broken.self) {
            try await Pipeline(speech: BrokenSpeech()).run(speech, context: Context(), mode: .dictate)
        }
    }
}

@Suite struct LearnedFixPipelineTests {
    @Test("A fix saved from the popover spells the next dictation")
    func appliesFix() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("morse-tests-\(UUID().uuidString)")
        let learned = LearnedWords(url: folder.appendingPathComponent("learned.txt"))
        let words = WordSources.user(words: WordFile(url: folder.appendingPathComponent("words.txt")), learned: learned)
        let pipeline = Pipeline(speech: FakeSpeech(reply: "Open mor se and para keet."), words: words)

        let before = try await pipeline.run(speech, context: Context(), mode: .dictate)
        #expect(before.outcome == .paste("Open mor se and para keet."))

        try learned.learn(heard: "mor se", written: "Morse")
        try learned.learn(heard: "para keet.", written: "Parakeet")
        let after = try await pipeline.run(speech, context: Context(), mode: .dictate)
        #expect(after.outcome == .paste("Open Morse and Parakeet."))
    }
}
