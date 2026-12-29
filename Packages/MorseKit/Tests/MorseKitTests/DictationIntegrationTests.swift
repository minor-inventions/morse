import Foundation
import MorseCore
import MorseSpeech
import MorseText
import Testing

@testable import MorseDictation
@testable import MorseModels
@testable import MorseShell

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

    private let scratch = TestFolder()
    private let samples = [Float](repeating: 0.1, count: Audio.shortest)

    @Test("Fix a Word changes the next take in an editor and preserves prose. An explicit spelling wins in both.")
    func spokenCorrection() async throws {
        let dictionary = UserWords(folder: scratch.url)
        let spoken = "Do you use state funds for this?"
        let pipeline = Pipeline(
            speech: Speech(raw: spoken), starter: .starter, words: dictionary)
        let code = await pipeline.prepare(Context(place: .codeEditor))
        let prose = await pipeline.prepare(Context(place: .prose))
        let editor = try await pipeline.run(samples, prepared: code, mode: .dictate)
        let browser = try await pipeline.run(samples, prepared: prose, mode: .dictate)
        #expect(editor.outcome == .paste("Do you useState funds for this?"))
        #expect(browser.outcome == .paste(spoken))

        let heard = try #require(dictionary.vocabulary().list.correction(for: "useState").said)
        #expect(heard == "use state")
        try dictionary.learn(heard: heard, written: "use state")
        for prepared in [code, prose] {
            let fixed = try await pipeline.run(samples, prepared: prepared, mode: .dictate)
            #expect(fixed.outcome == .paste(spoken))
        }

        try dictionary.words.update { try $0.add(.init(said: "use state", written: "StateHook")) }
        for prepared in [code, prose] {
            let explicit = try await pipeline.run(samples, prepared: prepared, mode: .dictate)
            #expect(explicit.outcome == .paste("Do you StateHook funds for this?"))
        }
    }

    @Test(
        "Only an unfinished phrase may disappear. Earlier instructions survive paste.",
        arguments: [
            ("We can't deploy, we need approval.", "We need approval.", false),
            ("I already agreed, you can send it.", "You can send it.", false),
            ("Don't publish the draft. I was going to, we should review it.", "We should review it.", false),
            (
                "Don't publish the draft. I was going to, we should review it.",
                "Don't publish the draft. We should review it.", true
            ),
        ])
    @MainActor func restart(_ said: String, _ reply: String, _ safe: Bool) async throws {
        let engine = LocalTextTests.Engine(isInstalled: true, answer: reply)
        let pipeline = Pipeline(
            speech: Speech(raw: said), starter: .starter, cleanup: LocalCleanup(model: .downloaded, engine: engine))
        let result = try await pipeline.run(samples, context: Context(place: .prose), mode: .clean)
        #expect(result.outcome == .paste(safe ? reply : said))
        if !safe { #expect(result.cleanup == .failed(.unusable)) }
    }

    @Test("Cleanup cannot drop a spoken flag. Dictation finds the exact fallback after a reload.")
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

        let history = HistoryFile(url: scratch.url.appendingPathComponent("history.json"))
        var recent = RecentDictations()
        recent.add(text, app: "Ghostty")
        recent.add("Unrelated", app: "Mail")
        try history.save(recent)
        let matches = HistorySearch(history.load(), query: "ghost --dry-run")
        let selected = try #require(matches.move(.down, from: nil))
        #expect(selected.text == expected)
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
            samples, prepared: prepared, mayCopy: { true },
            copy: {
                recovered.append($0); return true
            })
        #expect(notice == .micInterrupted(copied: true))
        #expect(recovered == ["Um useState without the logs."])
        #expect(await provider.sent.isEmpty)
    }
}
