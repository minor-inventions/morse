import MorseCore
import MorseModels
import MorseSpeech
import Testing

@testable import MorsePipeline

actor PauseTestSpeech: LocalPauseSpeech {
    let name = "Synthetic"
    private var replies: [String?]
    private(set) var lengths: [Int] = []
    private(set) var lists: [WordList] = []

    private let cancelAt: Int?
    nonisolated let style: TextRules

    init(_ replies: [String?], cancelAt: Int? = nil, style: TextRules = .none) {
        self.replies = replies
        self.cancelAt = cancelAt
        self.style = style
    }

    func transcribe(_ samples: [Float]) async throws -> String {
        try await transcribe(samples, words: .empty)
    }

    func transcribe(_ samples: [Float], words: WordList) async throws -> String {
        lengths.append(samples.count)
        lists.append(words)
        if lengths.count == cancelAt { withUnsafeCurrentTask { $0?.cancel() } }
        struct Failure: Error {}
        guard !replies.isEmpty, let text = replies.removeFirst() else { throw Failure() }
        return text
    }
}

private actor CheckCleanup: Cleanup {
    let name = "Synthetic"
    private(set) var inputs: [String] = []

    func clean(_ text: String, firstText: @escaping @Sendable () -> Void) async throws -> String {
        inputs.append(text)
        return text
    }
}

private actor OtherEngine: SpeechToText {
    let name = "Synthetic"
    func transcribe(_ samples: [Float]) async throws -> String { "Never early" }
}

private let voice = [Float](repeating: 0.1, count: 5 * Audio.sampleRate)
private let pause = [Float](repeating: 0.001, count: 9600)

@Suite struct PauseDictationTests {
    @Test("A long pause moves speech work before release, with one final spelling and cleanup pass")
    func beforeRelease() async throws {
        let model = PauseTestSpeech(["Open the project file."])
        let cleanup = CheckCleanup()
        let user = WordList(parsing: "project file -> App.swift")
        let context = Context(place: .terminal, words: WordList(parsing: "other file -> Other.swift"))
        let pipeline = Pipeline(speech: model, words: user, cleanup: cleanup, skipsCleanText: false)
        var trial = try #require(
            PauseDictation(
                take: 1, start: .dictationKey, tapped: false, secret: false, pipeline: pipeline, context: context,
                longPrompts: true))
        let samples = voice + pause
        await trial.observe(samples)
        #expect(await model.lengths == [89600])
        #expect(await model.lists == [WordList(parsing: "other file -> Other.swift\nproject file -> App.swift")])
        #expect(await cleanup.inputs.isEmpty)
        let final = trial.finalAudio(
            samples, take: 1, start: .dictationKey, secret: false, speech: model, context: context)
        let result = try await Pipeline(speech: final.speech, words: user, cleanup: cleanup, skipsCleanText: false)
            .run(final.samples, context: context, mode: .clean)
        #expect(result.outcome == .paste("Open the App.swift."))
        #expect(await cleanup.inputs == ["Open the App.swift."])
        #expect(await model.lengths == [89600])
    }

    @Test("Wait for real quiet after five seconds and decode each section once, including the release tail")
    func distinctSections() async throws {
        let model = PauseTestSpeech(["First sentence.", "Next sentence.", "Keep the ending!"])
        let context = Context()
        let pipeline = Pipeline(speech: model)
        var trial = try #require(
            PauseDictation(
                take: 2, start: .dictationKey, tapped: false, secret: false, pipeline: pipeline, context: context,
                longPrompts: true))
        await trial.observe(voice)
        await trial.observe(voice + pause.prefix(9000))
        let first = voice + pause
        await trial.observe(first)
        await trial.observe(first + pause)
        let second = first + pause + voice + pause
        await trial.observe(second)
        #expect(await model.lengths == [89600, 99200])
        let final = trial.finalAudio(
            second + voice.prefix(20000), take: 2, start: .dictationKey, secret: false, speech: model, context: context)
        let result = try await Pipeline(speech: final.speech).run(final.samples, context: context, mode: .dictate)
        #expect(result.outcome == .paste("First sentence. Next sentence. Keep the ending!"))
        #expect(await model.lengths == [89600, 99200, 20000])
    }

    @Test(
        "Fall back to the whole recording on uncertain punctuation, repeated words or an empty decode",
        arguments: [
            ("Was it ready?", "For release."), ("Use the", "New file."), ("Keep this.", "this literal."),
            ("Run all tests.", "Tests first."), ("Run all tests.", "All tests must pass."), ("Keep this.", ""),
        ])
    func ambiguousBoundary(first: String, second: String) async throws {
        let model = PauseTestSpeech([first, second, "Whole recording."])
        let context = Context()
        var trial = try #require(
            PauseDictation(
                take: 1, start: .dictationKey, tapped: false, secret: false, pipeline: Pipeline(speech: model),
                context: context, longPrompts: true))
        await trial.observe(voice + pause)
        let samples = voice + pause + voice
        let final = trial.finalAudio(
            samples, take: 1, start: .dictationKey, secret: false, speech: model, context: context)
        let result = try await Pipeline(speech: final.speech).run(final.samples, context: context, mode: .dictate)
        #expect(result.outcome == .paste("Whole recording."))
        #expect(await model.lengths.last == samples.count)
    }

    @Test("A failed section discards the draft even on another poll of that pause", arguments: [true, false])
    func failedSection(throwsError: Bool) async throws {
        let model = PauseTestSpeech(["Start here.", throwsError ? nil : "", "Whole recording."])
        let context = Context()
        var trial = try #require(
            PauseDictation(
                take: 1, start: .dictationKey, tapped: false, secret: false, pipeline: Pipeline(speech: model),
                context: context, longPrompts: true))
        let samples = voice + pause + voice + pause
        await trial.observe(voice + pause)
        await trial.observe(samples)
        await trial.observe(samples + pause)
        let final = trial.finalAudio(
            samples + pause, take: 1, start: .dictationKey, secret: false, speech: model, context: context)
        let result = try await Pipeline(speech: final.speech).run(final.samples, context: context, mode: .dictate)
        #expect(result.outcome == .paste("Whole recording."))
        #expect(await model.lengths == [89600, 89600, 188800])
    }

    @Test("A short, soft word in the flush survives the hands-free trim and forces a full decode")
    func softEnding() async throws {
        let model = PauseTestSpeech(["Deploy.", "Deploy tomorrow."])
        let context = Context()
        var trial = try #require(
            PauseDictation(
                take: 1, start: .dictationKey, tapped: true, secret: false, pipeline: Pipeline(speech: model),
                context: context, longPrompts: true))
        let first = voice + pause
        await trial.observe(first)
        let soft = [Float](repeating: 0.004, count: 1600)
        let samples = first + pause + soft + [Float](repeating: 0.001, count: 32000)
        let final = trial.finalAudio(
            samples, take: 1, start: .dictationKey, secret: false, speech: model, context: context)
        #expect(final.samples.count == 116800)
        #expect(final.samples.contains(0.004))
        let result = try await Pipeline(speech: final.speech).run(final.samples, context: context, mode: .dictate)
        #expect(result.outcome == .paste("Deploy tomorrow."))
        #expect(await model.lengths == [89600, 116800])
    }

    @Test("Both trials default off. Only taps can use the phrase, and neither trial runs on questions or secrets")
    func optIn() {
        func trial(
            _ start: Route.Start = .dictationKey, tapped: Bool = true, secret: Bool = false,
            speech: any SpeechToText = PauseTestSpeech([]), long: Bool = false, stop: Bool = false
        ) -> PauseDictation? {
            PauseDictation(
                take: 1, start: start, tapped: tapped, secret: secret, pipeline: Pipeline(speech: speech),
                context: Context(), longPrompts: long, stopPhrase: stop)
        }
        #expect(trial() == nil)
        #expect(trial(tapped: false, stop: true) == nil)
        #expect(trial(.wake, long: true, stop: true) == nil)
        #expect(trial(.assistantKey, long: true, stop: true) == nil)
        #expect(trial(secret: true, long: true, stop: true) == nil)
        #expect(trial(speech: OtherEngine(), long: true, stop: true) == nil)
    }

    @Test("A blocked mic, silence, mis-press and too-long snapshot never trigger early work")
    func bounds() async throws {
        let model = PauseTestSpeech([])
        let pipeline = Pipeline(speech: model)
        var trial = try #require(
            PauseDictation(
                take: 1, start: .dictationKey, tapped: true, secret: false, pipeline: pipeline, context: Context(),
                longPrompts: true, stopPhrase: true))
        for samples in [
            Array(voice.prefix(350)), [Float](repeating: 0, count: 96000), [Float](repeating: 0.001, count: 96000),
            [Float](repeating: 0.1, count: 91 * Audio.sampleRate) + pause,
        ] {
            await trial.observe(samples)
        }
        #expect(await model.lengths.isEmpty)
    }

    @Test("A cancelled tail decode never starts cleanup, even when the engine still returns words")
    func cancelTail() async throws {
        let model = PauseTestSpeech(["Check this.", "Cancelled."], cancelAt: 2)
        let cleanup = CheckCleanup()
        let context = Context()
        var trial = try #require(
            PauseDictation(
                take: 1, start: .dictationKey, tapped: false, secret: false, pipeline: Pipeline(speech: model),
                context: context, longPrompts: true))
        await trial.observe(voice + pause)
        let final = trial.finalAudio(
            voice + pause + voice, take: 1, start: .dictationKey, secret: false, speech: model, context: context)
        let task = Task {
            try await Pipeline(speech: final.speech, cleanup: cleanup, skipsCleanText: false)
                .run(final.samples, context: context, mode: .clean)
        }
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(await cleanup.inputs.isEmpty)
    }

    @Test("An edit to user words forces a full decode with the final vocabulary, including the engine's style")
    func editWords() async throws {
        let model = PauseTestSpeech(["Old words.", "Run my tool in 2 minutes."], style: .cohere)
        let edited = WordList(parsing: "my tool -> MyTool")
        let context = Context()
        var trial = try #require(
            PauseDictation(
                take: 1, start: .dictationKey, tapped: false, secret: false, pipeline: Pipeline(speech: model),
                context: context, longPrompts: true))
        await trial.observe(voice + pause)
        let final = trial.finalAudio(
            voice + pause + voice, take: 1, start: .dictationKey, secret: false, speech: model, context: context)
        let result = try await Pipeline(speech: final.speech, words: edited)
            .run(final.samples, context: context, mode: .dictate)
        #expect(result.outcome == .paste("Run MyTool in two minutes."))
        #expect(await model.lists == [.empty, edited])
        #expect(await model.lengths == [89600, 169600])
    }

    @Test(
        "A stale take, context, engine, changed audio, switch to Ask or newly private field cannot reuse a draft",
        arguments: ["take", "context", "engine", "audio", "ask", "secret"])
    func stale(changed: String) async throws {
        let model = PauseTestSpeech(["Draft.", "Whole take."])
        let context = Context()
        var trial = try #require(
            PauseDictation(
                take: 1, start: .dictationKey, tapped: false, secret: false, pipeline: Pipeline(speech: model),
                context: context, longPrompts: true))
        var samples = voice + pause
        await trial.observe(samples)
        if changed == "audio" { samples[10] = 0.04 }
        let engine = changed == "engine" ? PauseTestSpeech(["Whole take."]) : model
        let place = changed == "context" ? Context(place: .codeEditor) : context
        let start: Route.Start = changed == "ask" ? .assistantKey : .dictationKey
        let final = trial.finalAudio(
            samples, take: changed == "take" ? 2 : 1, start: start, secret: changed == "secret",
            speech: engine, context: place)
        let result = try await Pipeline(speech: final.speech).run(
            final.samples, context: place, mode: .dictate, routing: Routing(start: start))
        #expect(result.outcome == (changed == "ask" ? .ask("Whole take.") : .paste("Whole take.")))
    }

    @Test("A final syllable shorter than a quarter second needs the preceding words, even with silence after it")
    func shortTail() async throws {
        let model = PauseTestSpeech(["Keep it.", "Keep it off."])
        let context = Context()
        var trial = try #require(
            PauseDictation(
                take: 1, start: .dictationKey, tapped: false, secret: false, pipeline: Pipeline(speech: model),
                context: context, longPrompts: true))
        await trial.observe(voice + pause)
        let samples = voice + pause + pause + Array(voice.prefix(1600)) + pause
        let final = trial.finalAudio(
            samples, take: 1, start: .dictationKey, secret: false, speech: model, context: context)
        let result = try await Pipeline(speech: final.speech).run(final.samples, context: context, mode: .dictate)
        #expect(result.outcome == .paste("Keep it off."))
        #expect(await model.lengths == [89600, 110400])
    }
}
