import MorseCore
import MorseKeys
import MorseShell
import MorseSpeech
import Testing

@testable import MorsePipeline

private let body = [Float](repeating: 0.08, count: 24000)
private let gap = [Float](repeating: 0.001, count: 9600)
private let command = [Float](repeating: 0.06, count: 14400)
private let firstPause = body + gap + command + gap
private let confirmed = firstPause + [Float](repeating: 0.001, count: 6400)

@Suite struct PauseStopTests {
    @Test("A tap ends only on a separate spoken command confirmed against the full take after more quiet")
    func voiceStop() async throws {
        var trigger = Trigger(.oneKey(lone: false))
        #expect(trigger.handle(.down(.main), at: 0) == [.listen])
        #expect(trigger.handle(.up(.main), at: 0.1).isEmpty)
        let model = PauseTestSpeech(["Stop dictation.", "Ship it. Stop dictation."])
        let context = Context()
        let pipeline = Pipeline(speech: model)
        var trial = try #require(
            PauseDictation(
                take: 1, start: .dictationKey, tapped: trigger.isHandsFree, secret: false, pipeline: pipeline,
                context: context, stopPhrase: true))
        await trial.observe(firstPause)
        await trial.observe(firstPause)
        await trial.observe(Array(confirmed.dropLast()))
        #expect(!trial.shouldStop(firstPause, take: 1, start: .dictationKey, secret: false, pipeline: pipeline))
        #expect(await model.lengths.count == 1)
        await trial.observe(confirmed)
        #expect(trial.shouldStop(confirmed, take: 1, start: .dictationKey, secret: false, pipeline: pipeline))
        #expect(trigger.handle(.ended, at: 3.9) == [.finish])
        #expect(trigger.handle(.ended, at: 4).isEmpty)
        let final = trial.finalAudio(
            confirmed + gap, take: 1, start: .dictationKey, secret: false, speech: model, context: context,
            endedByVoice: true)
        let result = try await Pipeline(speech: final.speech).run(final.samples, context: context, mode: .dictate)
        #expect(result.outcome == .paste("Ship it."))
        #expect(await model.lengths.count == 2)
    }

    @Test(
        "Quoted, mid-sentence, unstable, or missing earlier speech stays literal",
        arguments: [
            "Say “stop dictation.”", "Say \"stop dictation\".", "Say ‘stop dictation’.",
            "Say “ship it. Stop dictation.", "How to stop dictation.", "Stop dictation and start again.",
            "Ship it. Stop dictation?", "Ship it. Stop dedication.", "Stop dictation.",
        ])
    func literal(heard: String) async throws {
        let model = PauseTestSpeech(["Stop dictation.", heard, heard])
        let context = Context()
        let pipeline = Pipeline(speech: model)
        var trial = try #require(
            PauseDictation(
                take: 1, start: .dictationKey, tapped: true, secret: false, pipeline: pipeline,
                context: context, stopPhrase: true))
        await trial.observe(firstPause)
        await trial.observe(confirmed)
        let stop = trial.shouldStop(confirmed, take: 1, start: .dictationKey, secret: false, pipeline: pipeline)
        #expect(!stop)
        let final = trial.finalAudio(
            confirmed, take: 1, start: .dictationKey, secret: false, speech: model, context: context,
            endedByVoice: stop)
        let result = try await Pipeline(speech: final.speech).run(final.samples, context: context, mode: .dictate)
        #expect(result.outcome == .paste(heard))
    }

    @Test("The command by itself ends a tap without pasting or cleaning anything")
    func onlyCommand() async throws {
        let model = PauseTestSpeech(["STOP DICTATION!", "Stop dictation."])
        let context = Context()
        let pipeline = Pipeline(speech: model)
        var trial = try #require(
            PauseDictation(
                take: 1, start: .dictationKey, tapped: true, secret: false, pipeline: pipeline,
                context: context, stopPhrase: true))
        let samples = command + gap
        await trial.observe(samples)
        await trial.observe(samples + gap)
        #expect(trial.shouldStop(samples + gap, take: 1, start: .dictationKey, secret: false, pipeline: pipeline))
        let final = trial.finalAudio(
            samples + gap, take: 1, start: .dictationKey, secret: false, speech: model, context: context,
            endedByVoice: true)
        let result = try await Pipeline(speech: final.speech).run(final.samples, context: context, mode: .clean)
        #expect(result.outcome == .skip(.noWords))
        #expect(result.cleanup == nil)
    }

    @Test(
        "A manual stop or any speech after confirmation keeps the phrase and the new words", arguments: [true, false])
    func recheck(lateSpeech: Bool) async throws {
        let literal = "Ship it. Stop dictation."
        let expected = lateSpeech ? literal + " Tomorrow." : literal
        let model = PauseTestSpeech(["Stop dictation.", literal, expected])
        let context = Context()
        let pipeline = Pipeline(speech: model)
        var trial = try #require(
            PauseDictation(
                take: 1, start: .dictationKey, tapped: true, secret: false, pipeline: pipeline, context: context,
                stopPhrase: true))
        await trial.observe(firstPause)
        await trial.observe(confirmed)
        let tail = lateSpeech ? [Float](repeating: 0.004, count: 160) : []
        let flushed = confirmed + gap + tail + gap
        #expect(
            trial.shouldStop(flushed, take: 1, start: .dictationKey, secret: false, pipeline: pipeline) == !lateSpeech)
        #expect(!trial.shouldStop(confirmed, take: 2, start: .dictationKey, secret: false, pipeline: pipeline))
        #expect(!trial.shouldStop(confirmed, take: 1, start: .assistantKey, secret: false, pipeline: pipeline))
        #expect(!trial.shouldStop(confirmed, take: 1, start: .dictationKey, secret: true, pipeline: pipeline))
        let edited = Pipeline(speech: model, words: WordList(parsing: "ship it -> shipIt"))
        #expect(!trial.shouldStop(confirmed, take: 1, start: .dictationKey, secret: false, pipeline: edited))
        let final = trial.finalAudio(
            flushed, take: 1, start: .dictationKey, secret: false, speech: model, context: context,
            endedByVoice: lateSpeech)
        let result = try await Pipeline(speech: final.speech).run(final.samples, context: context, mode: .dictate)
        #expect(result.outcome == .paste(expected))
        if lateSpeech { #expect(final.samples.contains(0.004)) }
    }

    @Test("Continuous speech, a too-short pause, or new words before confirmation never end the take")
    func continuing() async throws {
        let model = PauseTestSpeech(["Stop dictation.", "Stop dictation."])
        let pipeline = Pipeline(speech: model)
        var trial = try #require(
            PauseDictation(
                take: 1, start: .dictationKey, tapped: true, secret: false, pipeline: pipeline, context: Context(),
                stopPhrase: true))
        var continuous = trial
        await continuous.observe(body + command + gap)
        await trial.observe(Array(firstPause.dropLast()))
        #expect(await model.lengths.isEmpty)
        await trial.observe(firstPause)
        await trial.observe(firstPause + command + gap)
        let latest = firstPause + command + gap
        #expect(!trial.shouldStop(latest, take: 1, start: .dictationKey, secret: false, pipeline: pipeline))
    }

    @Test("Enabling both trials never consumes the same pause twice or loses a long prompt before the command")
    func both() async throws {
        let model = PauseTestSpeech(["Stop dictation.", "Keep the full prompt. Stop dictation."])
        let context = Context()
        let pipeline = Pipeline(speech: model)
        var trial = try #require(
            PauseDictation(
                take: 1, start: .dictationKey, tapped: true, secret: false, pipeline: pipeline, context: context,
                longPrompts: true, stopPhrase: true))
        let samples = [Float](repeating: 0.08, count: 96000) + gap + command + gap
        await trial.observe(samples)
        await trial.observe(samples + gap)
        #expect(trial.shouldStop(samples + gap, take: 1, start: .dictationKey, secret: false, pipeline: pipeline))
        let final = trial.finalAudio(
            samples + gap, take: 1, start: .dictationKey, secret: false, speech: model, context: context,
            endedByVoice: true)
        let result = try await Pipeline(speech: final.speech).run(final.samples, context: context, mode: .dictate)
        #expect(result.outcome == .paste("Keep the full prompt."))
        #expect(await model.lengths == [24000, 139200])
    }
}
