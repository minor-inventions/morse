import Foundation
import MorseCore
import MorseModels
import MorsePipeline
import MorseSpeech
import Testing

@Suite struct DictationIntegrationTests {
    private struct Speech: SpeechToText {
        let name = "Scripted"
        let raw: String
        func transcribe(_ samples: [Float]) async -> String { Transcript.clean(raw) }
    }

    private actor Provider: Cleanup {
        nonisolated let name = "Scripted cleanup"
        private(set) var sent: [String] = []

        func clean(_ text: String, firstText: @escaping @Sendable () -> Void) async -> String {
            sent.append(text)
            firstText()
            return "Check the PR for CI/CD and run the tests on items[0] (only on failure)."
        }
    }

    private let samples = [Float](repeating: 0.1, count: Audio.shortest)

    @Test("Fix a Word changes the next take in an editor and preserves prose. An explicit spelling wins in both.")
    func spokenCorrection() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let learned = LearnedWords(url: folder.appendingPathComponent("learned.txt"))
        let words = WordFile(url: folder.appendingPathComponent("words.txt"))
        let spoken = "Do you use state funds for this?"
        let pipeline = Pipeline(
            speech: Speech(raw: spoken), starter: .starter, words: WordSources.user(words: words, learned: learned))
        let code = await pipeline.prepare(Context(place: .codeEditor))
        let prose = await pipeline.prepare(Context(place: .prose))
        let editor = try await pipeline.run(samples, prepared: code, mode: .dictate)
        let browser = try await pipeline.run(samples, prepared: prose, mode: .dictate)
        #expect(editor.outcome == .paste("Do you useState funds for this?"))
        #expect(browser.outcome == .paste(spoken))

        let heard = try #require(learned.vocabulary(words: words).list.correction(for: "useState").said)
        #expect(heard == "use state")
        try learned.learn(heard: heard, written: "use state", words: words)
        for prepared in [code, prose] {
            let fixed = try await pipeline.run(samples, prepared: prepared, mode: .dictate)
            #expect(fixed.outcome == .paste(spoken))
        }

        try words.update { try $0.add(.init(said: "use state", written: "StateHook")) }
        for prepared in [code, prose] {
            let explicit = try await pipeline.run(samples, prepared: prepared, mode: .dictate)
            #expect(explicit.outcome == .paste("Do you StateHook funds for this?"))
        }
    }

    @Test("Cleanup cannot drop a spoken flag. Home finds the exact fallback after a reload.")
    func protectedHistory() async throws {
        let provider = Provider()
        let speech = Speech(
            raw: "Um check the P R for CI CD and run the tests dash dash dry dash run on items[0] (only on failure).")
        let pipeline = Pipeline(speech: speech, starter: .starter, cleanup: provider)
        let context = Context(place: .terminal, words: WordList(parsing: "unused word -> LocalName"))
        let result = try await pipeline.run(samples, context: context, mode: .clean)
        let expected = "Um check the PR for CI/CD and run the tests --dry-run on items[0] (only on failure)."
        #expect(await provider.sent == [expected])
        #expect(result.cleanup == .failed(.changedMeaning))
        guard case .paste(let text) = result.outcome else {
            Issue.record("Expected the original instruction")
            return
        }
        #expect(text == expected)

        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let history = HistoryFile(url: folder.appendingPathComponent("history.json"))
        var recent = RecentDictations()
        recent.add(text, app: "Ghostty")
        recent.add("Unrelated", app: "Mail")
        try history.save(recent)
        let matches = HistorySearch(history.load(), query: "ghost --dry-run")
        let selected = try #require(matches.move(.down, from: nil))
        #expect(selected.text == expected)
        #expect(CodingBrief.draft(for: selected) == expected)
    }

    @Test("Private and interrupted prompts use local spelling without consulting the configured provider")
    @MainActor func localOnly() async throws {
        let provider = Provider()
        let pipeline = Pipeline(
            speech: Speech(raw: "Um use state without the logs."), starter: .starter, cleanup: provider)
        let prepared = await pipeline.prepare(Context(place: .codeEditor))
        let result = try await pipeline.run(samples, prepared: prepared, mode: .next(cleanupOn: true, secret: true))
        #expect(result.outcome == .paste("Um useState without the logs."))
        #expect(result.cleanup == nil)
        var recovered: [String] = []
        let notice = await pipeline.recoverInterrupted(
            samples, prepared: prepared, mayCopy: { true }, copy: { recovered.append($0) })
        #expect(notice == .micInterrupted(copied: true))
        #expect(recovered == ["Um useState without the logs."])
        #expect(await provider.sent.isEmpty)
    }
}
