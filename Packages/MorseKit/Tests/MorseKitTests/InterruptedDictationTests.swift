import MorseCore
import MorseModels
import MorseSpeech
import MorseText
import Testing

@testable import MorseDictation

private actor LocalSpeech: SpeechToText {
    nonisolated let name = "Synthetic speech"
    private(set) var heard: [Float] = []
    let reply: String
    let whileTranscribing: @MainActor @Sendable () -> Void

    init(_ reply: String, whileTranscribing: @escaping @MainActor @Sendable () -> Void = {}) {
        self.reply = reply
        self.whileTranscribing = whileTranscribing
    }

    func transcribe(_ samples: [Float]) async -> String {
        heard = samples
        await whileTranscribing()
        return reply
    }
}

private struct UnexpectedCleanup: Cleanup {
    let name = "Test only"

    func clean(_ text: String, firstText: @escaping @Sendable () -> Void) async throws -> String {
        Issue.record("An incomplete take must never reach cleanup")
        return text
    }
}

@MainActor
@Suite struct InterruptedDictationTests {
    let samples = [Float](repeating: 0.1, count: 8_000)
    let prepared = PreparedContext(Context(place: .terminal, words: WordList(parsing: "app model -> AppModel")))

    @Test("Recover the captured words locally, with spelling, a warning and no automatic paste")
    func partial() async {
        let speech = LocalSpeech("Um open app model")
        let pipeline = Pipeline(speech: speech, cleanup: UnexpectedCleanup(), skipsCleanText: false)
        var copied: [String] = []
        let notice = await pipeline.recoverInterrupted(
            samples, prepared: prepared, mayCopy: { true },
            copy: {
                copied.append($0); return true
            })
        #expect(await speech.heard == samples)
        #expect(copied == ["Um open AppModel"])
        #expect(notice.message == "Microphone disconnected. Partial text copied.")
        #expect(notice.fix == nil)
    }

    @Test("A rejected clipboard write never offers an unrelated paste")
    func rejectedCopy() async {
        var attempted = false
        let notice = await Pipeline(speech: LocalSpeech("A partial sentence")).recoverInterrupted(
            samples, prepared: prepared, mayCopy: { true },
            copy: { _ in
                attempted = true; return false
            })
        #expect(attempted)
        #expect(notice == .micInterrupted(copied: false))
    }

    @Test("A private take is discarded before the speech model")
    func secret() async {
        let speech = LocalSpeech("Must not be heard")
        let notice = await Pipeline(speech: speech).recoverInterrupted(
            samples, prepared: prepared, mayCopy: { false },
            copy: { _ in
                Issue.record("Copied a secret"); return false
            })
        #expect(await speech.heard.isEmpty)
        #expect(notice.message == "Microphone disconnected. Nothing copied.")
    }

    @Test("New secure input while transcribing vetoes the copy")
    func lateSecret() async {
        var secure = false
        let speech = LocalSpeech("Must not be copied") { secure = true }
        let notice = await Pipeline(speech: speech).recoverInterrupted(
            samples, prepared: prepared, mayCopy: { !secure },
            copy: { _ in
                Issue.record("Copied a secret"); return false
            })
        #expect(secure)
        #expect(notice == .micInterrupted(copied: false))
    }

    @Test("Cancellation during transcription discards the result")
    func cancel() async {
        let speech = LocalSpeech("Never copied") { withUnsafeCurrentTask { $0?.cancel() } }
        let job = Task {
            await Pipeline(speech: speech).recoverInterrupted(
                samples, prepared: prepared, mayCopy: { true },
                copy: { _ in
                    Issue.record("Copied after cancellation"); return false
                }
            )
        }
        #expect(await job.value == .micInterrupted(copied: false))
    }

    @Test(
        "No speech reaches the model for silence or a mis-press",
        arguments: [(8_000, Float(0)), (8_000, 0.0005), (500, 0.1)])
    func silence(count: Int, level: Float) async {
        let speech = LocalSpeech("Invented words")
        let notice = await Pipeline(speech: speech).recoverInterrupted(
            Array(repeating: level, count: count), prepared: prepared, mayCopy: { true },
            copy: { _ in
                Issue.record("Copied silence"); return false
            })
        #expect(await speech.heard.isEmpty)
        #expect(notice == .micInterrupted(copied: false))
    }
}
