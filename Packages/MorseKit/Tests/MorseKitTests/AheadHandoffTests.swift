import MorseCore
import MorsePipeline
import MorseShell
import MorseSpeech
import MorseTurnTaking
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
        let lastWord = [Float](repeating: resumed ? 0.004 : 0.001, count: 160)
        let final = prefix + lastWord + [Float](repeating: 0.001, count: Audio.sampleRate)
        let handoff = AheadTranscript.finalAudio(
            final, ahead: ahead, take: 1, pause: 1, trimQuiet: true, trace: Trace())
        let result = try await pipeline.run(
            handoff.samples, context: context, mode: .dictate, handoff: Routing(start: .assistantKey),
            transcript: await handoff.transcript?.value)

        #expect(result.outcome == .handedOff(resumed ? "What changed today" : "What changed"))
        #expect(await speech.decodes == (resumed ? 2 : 1))
        #expect(handoff.samples.count == (resumed ? final.count : 32_000))
    }

    @Test("Hands-free fallback keeps soft speech beyond the ordinary trim point", arguments: [1, 2])
    func handsFreeFallback(pause: Int) async throws {
        let speech = CountingSpeech()
        let pipeline = Pipeline(speech: speech)
        let context = Context()
        let prefix = [Float](repeating: 0.1, count: 16_000)
        let gap = [Float](repeating: 0.001, count: 19_200)
        let lastWord = [Float](repeating: 0.004, count: 1_600)
        let quietEnd = [Float](repeating: 0.001, count: 32_000)
        let final = prefix + gap + lastWord + quietEnd
        let text = Task { try? await pipeline.transcribe(prefix, context: context) }
        let ahead = AheadTranscript(take: 1, pause: 1, sampleEnd: prefix.count, text: text)
        #expect(await text.value == "What changed")

        let handoff = AheadTranscript.finalAudio(
            final, ahead: ahead, take: 1, pause: pause, trimQuiet: true, trace: Trace())
        let result = try await pipeline.run(
            handoff.samples, context: context, mode: .dictate, handoff: Routing(start: .assistantKey),
            transcript: await handoff.transcript?.value)
        #expect(result.outcome == .handedOff("What changed today"))
        #expect(await speech.decodes == 2)
        #expect(handoff.samples.count == 52_800)  // one second of room after "today"

        let otherTake = AheadTranscript.finalAudio(
            final, ahead: ahead, take: 2, pause: pause, trimQuiet: true, trace: Trace())
        #expect(otherTake.samples.count == 32_000)  // ordinary trim for an unrelated take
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
        return samples.dropFirst(Audio.sampleRate).contains(0.004) ? "What changed today" : "What changed"
    }
}
