import MorseCore
import MorseShell
import MorseSpeech
import Testing

@testable import MorsePipeline

/// A deterministic replay of the model's workload. Each amplitude tags a sentence,
/// so missing, overlapping or repeated audio is observable without a mic or a model.
/// "just test --filter PauseReplayTests" reports audio durations, never latency.
private actor ReplaySpeech: LocalPauseSpeech {
    let name = "Synthetic replay"
    private(set) var audio: [Float] = []
    private(set) var calls = 0

    func transcribe(_ samples: [Float]) async throws -> String {
        calls += 1
        audio += samples
        var lines: [String] = []
        var previous: Float = 0
        for sample in samples {
            if sample != previous, sample > 0 {
                lines.append(sample == 1 ? "Keep the ending!" : "Sentence \(Int(sample * 16)).")
            }
            previous = sample
        }
        return lines.joined(separator: " ")
    }
}

@Suite struct PauseReplayTests {
    @Test("Replay identical 5, 30 and 60 second prompts through batch and pause transcription")
    func replay() async throws {
        for seconds in [5, 30, 60] {
            // Each complete six-second section ends in 600 ms of quiet. The last
            // one has no pause at all. Release is immediately after its last sample.
            let count = max(1, seconds / 6)
            let section = 6 * Audio.sampleRate
            let quiet = [Float](repeating: 0, count: 9600)
            var samples: [Float] = []
            for number in 1..<count {
                samples += [Float](repeating: Float(number) / 16, count: section - quiet.count)
                samples += quiet
            }
            samples += [Float](repeating: 1, count: min(seconds, 6) * Audio.sampleRate)

            let context = Context()
            let batch = ReplaySpeech()
            let baseline = try await Pipeline(speech: batch).run(samples, context: context, mode: .dictate)
            let lines = (1..<count).map { "Sentence \($0)." } + ["Keep the ending!"]
            #expect(baseline.outcome == .paste(lines.joined(separator: " ")))
            #expect(await batch.calls == 1)
            let full = await batch.audio.count
            #expect(full == seconds * Audio.sampleRate)

            let local = ReplaySpeech()
            let pipeline = Pipeline(speech: local)
            var trial = try #require(
                PauseDictation(
                    take: 1, start: .dictationKey, tapped: false, secret: false, pipeline: pipeline, context: context,
                    longPrompts: true))
            for end in stride(from: Audio.sampleRate, through: full, by: Audio.sampleRate) {
                await trial.observe(Array(samples.prefix(end)))
            }
            let early = await local.audio.count
            let final = trial.finalAudio(
                samples, take: 1, start: .dictationKey, secret: false, speech: local, context: context)
            let result = try await Pipeline(speech: final.speech).run(
                final.samples, context: context, mode: .dictate)
            let replayed = await local.audio
            let calls = await local.calls
            let after = replayed.count - early
            #expect(result.outcome == baseline.outcome)
            #expect(replayed == samples)
            #expect(calls == count)
            #expect(after == min(seconds, 6) * Audio.sampleRate)
            print(
                "Synthetic \(seconds)s | batch after release \(full / Audio.sampleRate)s of audio"
                    + " | trial before \(early / Audio.sampleRate)s, after \(after / Audio.sampleRate)s"
                    + " | trial calls \(calls) | exact audio \(replayed == samples)"
                    + " | exact text \(result.outcome == baseline.outcome)"
            )
        }
    }
}
