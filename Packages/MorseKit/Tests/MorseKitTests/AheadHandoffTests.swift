import MorseCore
import MorsePipeline
import MorseSpeech
import MorseWake
import Testing

@Suite struct AheadHandoffTests {
    @Test("Audio after the snapshot is decoded only when it could contain speech", arguments: [true, false])
    func finalAudio(resumed: Bool) async throws {
        let speech = CountingSpeech()
        let pipeline = Pipeline(speech: speech)
        let context = Context()
        let prefix = [Float](repeating: 0.1, count: Audio.sampleRate)
        let text = Task { try? await pipeline.transcribe(prefix, context: context) }
        let ahead = AheadTranscript(take: 1, pause: 1, sampleEnd: prefix.count, text: text)
        #expect(await text.value == "What changed")

        // The last chunk arrived in stop(), before the ending watcher could see it.
        // A short, soft word followed by quiet should survive even if the whole suffix's RMS is low.
        let lastWord = [Float](repeating: resumed ? 0.006 : 0.001, count: 160)
        let final = prefix + lastWord + [Float](repeating: 0.001, count: Audio.sampleRate)
        let reusable = ahead.reusableText(take: 1, pause: 1, samples: final)
        let result = try await pipeline.run(
            final, context: context, mode: .dictate, routing: Routing(start: .assistantKey),
            transcript: await reusable?.value)

        #expect(result.outcome == .ask(resumed ? "What changed today" : "What changed"))
        #expect(await speech.decodes == (resumed ? 2 : 1))
    }

    @Test("A later take can reach the same pause number without accepting the previous judge")
    func staleJudge() {
        var end = DictationEnd(started: 0, judging: true)
        _ = end.heard(loudness: 0.1, at: 1)
        guard case .judge(let pause, _) = end.heard(loudness: 0.001, at: 1.2) else {
            Issue.record("Expected a judged pause")
            return
        }
        let previous = AheadTranscript(take: 1, pause: pause, sampleEnd: 1, text: Task { "What changed" })

        #expect(previous.matches(take: 1, pause: end.pause))
        #expect(!previous.matches(take: 2, pause: end.pause))
        #expect(!previous.matches(take: 1, pause: end.pause + 1))
    }
}

private actor CountingSpeech: SpeechToText {
    let name = "Counting speech"
    private(set) var decodes = 0

    func transcribe(_ samples: [Float]) async throws -> String {
        decodes += 1
        return samples.dropFirst(Audio.sampleRate).contains(0.006) ? "What changed today" : "What changed"
    }
}
