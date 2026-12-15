import Foundation
import Synchronization
import Testing

@testable import MorseCore
@testable import MorseModels
@testable import MorsePipeline
@testable import MorseSpeech
@testable import MorseVoice
@testable import MorseWake

// A woken question ends when Smart Turn hears it finished, and the answer starts while
// the user talks (docs/adr/0035-a-woken-turn-ends-when-an-on-mac-model-hears-the.md).

@Suite struct JudgedEndingTests {
    /// Feeds 100 ms slices from `from` to `to`; returns the first action and its time.
    func feed(_ end: inout DictationEnd, loud: Bool, from: Double, to: Double) -> (DictationEnd.Action, Double)? {
        for tenth in Int((from * 10).rounded()) + 1...Int((to * 10).rounded()) {
            let time = Double(tenth) / 10
            // A peek is tested on its own.
            if let action = end.heard(loudness: loud ? 0.1 : 0.001, at: time), action != .peek { return (action, time) }
        }
        return nil
    }

    func judgedPause(_ action: DictationEnd.Action) -> Int? {
        if case .judge(let pause, _) = action { pause } else { nil }
    }

    @Test("Heard as finished, a question ends 0.6 s after the last word, not two")
    func finishedEndsQuickly() throws {
        var end = DictationEnd(started: 0, judging: true)
        _ = feed(&end, loud: true, from: 0, to: 0.9)
        _ = feed(&end, loud: true, from: 0.9, to: 2)
        let (judge, at) = try #require(feed(&end, loud: false, from: 2, to: 3))
        let pause = try #require(judgedPause(judge))
        #expect(abs(at - 2.2) < 0.05)
        // The answer comes back 40 ms later: not yet 0.6 s.
        #expect(end.judged(complete: true, pause: pause, at: 2.24) == nil)
        let (finish, finishedAt) = try #require(feed(&end, loud: false, from: 2.2, to: 3))
        #expect(finish == .finish)
        #expect(abs(finishedAt - 2.6) < 0.05)
        #expect(end.lastSpeech == 2)
    }

    @Test("On a quiet mic, a soft last word is still talking: the pause starts after it, not under it")
    func softLastWord() throws {
        // Savi's mic: a room at 0.001, speech mostly 0.01–0.03, and last words ("font size",
        // "branch") at 0.005–0.008. Under a 0.01 floor the pause began at the loud part and
        // the turn ended on top of the soft word (research/turn-taking, `turn-bench mine`).
        var end = DictationEnd(started: 0, background: 0.001, judging: true)
        _ = feed(&end, loud: true, from: 0, to: 2)
        for tenth in 21...24 {
            let action = end.heard(loudness: 0.006, at: Double(tenth) / 10)
            #expect(action == nil || action == .peek)
        }
        let (judge, at) = try #require(feed(&end, loud: false, from: 2.4, to: 3))
        #expect(judgedPause(judge) != nil)
        #expect(abs(at - 2.6) < 0.05)
        #expect(end.lastSpeech == 2.4)
    }

    @Test("Smart Turn ends a turn early only when it's at least 90% sure; the room still raises the bar for talking")
    func tunedOnSavisVoice() throws {
        #expect(SmartTurn.defaultThreshold == 0.9)
        #expect(DictationEnd.speakingFloor == 0.004)
        // A noisy room (0.01) still needs twice its level to count as talking.
        #expect(DictationEnd(started: 0, background: 0.01).speaking == 0.02)
        #expect(DictationEnd(started: 0, background: 0.001).speaking == 0.004)
    }

    @Test("After the key, with the room unmeasured, a hum under 0.01 is still a pause, so the turn can end")
    func unmeasuredRoomKeepsTheOldFloor() throws {
        var end = DictationEnd(started: 0, background: 0, judging: false)
        #expect(end.speaking == Audio.quiet)
        _ = feed(&end, loud: true, from: 0, to: 1)
        // A fan at 0.006: no talking, so the 2 s pause ends it.
        var finished: Double?
        for tenth in 11...40 where finished == nil {
            if end.heard(loudness: 0.006, at: Double(tenth) / 10) == .finish { finished = Double(tenth) / 10 }
        }
        #expect(abs((finished ?? 0) - 3.0) < 0.05)
    }

    @Test("Heard as unfinished (\"and um…\"), it waits for the 2 s pause as before")
    func unfinishedWaits() throws {
        var end = DictationEnd(started: 0, judging: true)
        _ = feed(&end, loud: true, from: 0, to: 2)
        let (judge, _) = try #require(feed(&end, loud: false, from: 2, to: 3))
        #expect(end.judged(complete: false, pause: try #require(judgedPause(judge)), at: 2.25) == nil)
        var finished: Double?
        for tenth in 23...50 {
            if end.heard(loudness: 0.001, at: Double(tenth) / 10) == .finish {
                finished = Double(tenth) / 10
                break
            }
        }
        #expect(finished.map { abs($0 - 4.0) < 0.05 } == true)
    }

    @Test("An answer that comes after the pause is already 0.6 s old ends it at once")
    func lateAnswerEndsAtOnce() throws {
        var end = DictationEnd(started: 0, judging: true)
        _ = feed(&end, loud: true, from: 0, to: 1.5)
        let (judge, _) = try #require(feed(&end, loud: false, from: 1.5, to: 2))
        _ = feed(&end, loud: false, from: 1.7, to: 2.1)
        #expect(end.judged(complete: true, pause: try #require(judgedPause(judge)), at: 2.15) == .finish)
    }

    @Test("An answer about a pause the user has since talked through is ignored")
    func staleAnswerIgnored() throws {
        var end = DictationEnd(started: 0, judging: true)
        _ = feed(&end, loud: true, from: 0, to: 1)
        let (judge, _) = try #require(feed(&end, loud: false, from: 1, to: 1.5))
        let pause = try #require(judgedPause(judge))
        _ = feed(&end, loud: true, from: 1.2, to: 2.5)  // talking again
        #expect(end.judged(complete: true, pause: pause, at: 2.5) == nil)
        #expect(end.pause != pause)
    }

    @Test("Without judging, nothing is put to the model and the 2 s rule holds")
    func todayUnchanged() {
        var end = DictationEnd(started: 0)
        _ = feed(&end, loud: true, from: 0, to: 2)
        var actions: [DictationEnd.Action] = []
        for tenth in 21...45 {
            if let action = end.heard(loudness: 0.001, at: Double(tenth) / 10) { actions.append(action) }
        }
        #expect(!actions.contains { if case .judge = $0 { true } else { false } })
        #expect(actions.last == .finish)
    }

    @Test("After a second of talking it peeks once, so looking can start before the end; only when judging")
    func peekOnce() {
        var end = DictationEnd(started: 0, judging: true)
        var peeks: [Double] = []
        for tenth in 4...40 where end.heard(loudness: 0.1, at: Double(tenth) / 10) == .peek {
            peeks.append(Double(tenth) / 10)
        }
        #expect(peeks.count == 1)
        #expect(peeks.first.map { abs($0 - 1.4) < 0.05 } == true)  // a second after the first word, to the slice
        var plain = DictationEnd(started: 0)
        #expect((4...40).allSatisfy { plain.heard(loudness: 0.1, at: Double($0) / 10) == nil })
    }
}

@Suite struct OpenEndTests {
    @Test(
        "A transcript that stops on a filler, a joining word or a preposition isn't over",
        arguments: ["what's this, um", "how do I", "the difference between", "explain this chart and", "ask", "so", ""])
    func open(text: String) { #expect(OpenEnd.open(text)) }

    @Test(
        "A finished question isn't open, even when it ends on a short word",
        arguments: [
            "what's this error", "what does this button do", "what is this", "what's it for", "turn it on",
            "how many words is this?", "explain this chart.",
        ])
    func closed(text: String) { #expect(!OpenEnd.open(text)) }
}

@Suite struct TurnTimelineTests {
    @Test("One line of stage names and milliseconds after the last word; the first mark wins")
    func summary() {
        let timeline = TurnTimeline()
        timeline.mark(.wake, at: 10)
        timeline.mark(.lastSpeech, at: 12)
        timeline.mark(.endDecided, at: 12.5)
        timeline.mark(.endDecided, at: 14)  // later marks don't move it
        timeline.mark(.firstAudio, at: 13.4)
        #expect(timeline.wait == 1400)
        #expect(timeline.summary == "turn: wait 1400 ms | wake -2000, last speech 0, end 500, first audio 1400")
        #expect(timeline.milliseconds(from: .endDecided, to: .firstAudio) == 900)
    }

    @Test("Before the answer starts there's no wait to report")
    func noWait() {
        let timeline = TurnTimeline()
        timeline.mark(.wake, at: 1)
        #expect(timeline.wait == nil)
        #expect(timeline.summary.hasPrefix("turn: wait none"))
    }
}

@Suite struct FirstClauseTests {
    @Test("The first piece ends at the first comma after five words; the rest are whole sentences")
    func firstClause() {
        var cutter = Sentences(firstClause: true)
        let text =
            "Large language models predict the next word, one piece at a time, from patterns. They don't look facts up, ever. "
        var pieces: [String] = []
        for character in text { pieces += cutter.add(String(character)) }
        #expect(
            pieces == [
                "Large language models predict the next word,", "one piece at a time, from patterns.",
                "They don't look facts up, ever.",
            ])
    }

    @Test("A comma too early (\"Sure, …\") or inside a number doesn't cut it")
    func tooEarly() {
        var cutter = Sentences(firstClause: true)
        var pieces: [String] = []
        for character in "Sure, it costs about 1,500 dollars a year. " { pieces += cutter.add(String(character)) }
        #expect(pieces == ["Sure, it costs about 1,500 dollars a year."])
    }

    @Test("Off, the first sentence waits for its end as before")
    func off() {
        var cutter = Sentences()
        var pieces: [String] = []
        for character in "Large language models predict the next word, one piece at a time. " {
            pieces += cutter.add(String(character))
        }
        #expect(pieces == ["Large language models predict the next word, one piece at a time."])
    }
}

/// Records each request and answers 200 with nothing.
private final class Recording: HTTP {
    let requests = Mutex<[URLRequest]>([])
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        requests.withLock { $0.append(request) }
        return (Data(), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
    }
}

@Suite struct WarmupTests {
    @Test("Warming up sends one HEAD to the provider's root: no path, no key, no body")
    func headOnly() async throws {
        let http = Recording()
        let took = await Warmup.connect(to: URL(string: "https://api.openai.com/v1")!, http: http)
        #expect(took != nil)
        let request = try #require(http.requests.withLock { $0.first })
        #expect(request.httpMethod == "HEAD")
        #expect(request.url?.absoluteString == "https://api.openai.com/")
        #expect(request.httpBody == nil)
        #expect(request.allHTTPHeaderFields?.isEmpty ?? true)
    }

    @Test("Only https addresses are warmed: never a plain-text one")
    func httpsOnly() async {
        let http = Recording()
        #expect(await Warmup.connect(to: URL(string: "http://localhost:1234/v1")!, http: http) == nil)
        #expect(http.requests.withLock { $0.isEmpty })
    }

    @MainActor @Test("Only a cloud brain has an address to warm; reading it needs no key")
    func whichAddress() {
        let defaults = UserDefaults(suiteName: "warmup-\(UUID().uuidString)")!
        let settings = AssistantSettings(defaults: defaults)
        settings.brain = .cloud
        settings.cloud = .anthropic
        #expect(settings.warmupURL?.host == "api.anthropic.com")
        settings.cloud = .openAI
        #expect(settings.warmupURL?.host == "api.openai.com")
        settings.brain = .local
        #expect(settings.warmupURL == nil)
    }
}

/// A speech model that must not be asked.
private struct Untouchable: SpeechToText {
    let name = "Untouchable"
    func transcribe(_ samples: [Float]) async throws -> String {
        Issue.record("transcribed again")
        return "wrong"
    }
}

@Suite struct TranscriptAheadTests {
    @Test("A transcript made in the pause is used as is: the clip isn't transcribed again")
    func usesTranscript() async throws {
        let result = try await Pipeline(speech: Untouchable()).run(
            testTone, context: Context(), mode: .dictate, edges: SpokenEdges(phrase: ["hey", "jarvis"]),
            routing: Routing(start: .wake),
            transcript: "Hey Jarvis, ask how do LLMs work")
        #expect(result.outcome == .ask("How do LLMs work"))
    }
}

@Suite struct SmartTurnTests {
    @Test("The features are Whisper's shape: 80 bands of 800 frames for 8 s, any length in")
    func shape() {
        let features = WhisperFeatures(seconds: 8)
        #expect(features.frames == 800)
        #expect(features([Float](repeating: 0.01, count: 16_000)).count == 80 * 800)
        #expect(features([Float](repeating: 0.01, count: 200_000)).count == 80 * 800)
    }

    @Test("Each mel band is a triangle with Slaney's area norm")
    func filters() {
        let filters = WhisperFeatures.melFilters()
        #expect(filters.count == 201 * 80)
        for band in 0..<80 {
            let column = (0..<201).map { filters[$0 * 80 + band] }
            #expect(column.contains { $0 > 0 })
            #expect(column.allSatisfy { $0 >= 0 })
        }
    }

    @Test("The bundled model loads and answers with a chance between 0 and 1")
    func runs() throws {
        let model = try SmartTurn()
        let tone = (0..<48_000).map { Float(sin(Double($0) / 7)) * 0.1 }
        let p = try model.finished(tone)
        #expect(p >= 0 && p <= 1)
    }

    @Test("The bundled model answers within 2 s", .needsRealMac("a speed budget for real Macs"))
    func runsInTime() throws {
        let model = try SmartTurn()
        let tone = (0..<48_000).map { Float(sin(Double($0) / 7)) * 0.1 }
        let started = ContinuousClock.now
        _ = try model.finished(tone)
        #expect(started.duration(to: .now) < .seconds(2))
    }
}

/// Writes `pieces` a few milliseconds apart; counts requests, and notes when one was stopped.
private final class Streaming: Assistant, Sendable {
    let name = "Fake"
    let pieces: [String]
    let requests = Mutex(0)
    let stopped = Mutex(false)
    /// How many pieces it has written so far.
    let written = Mutex(0)
    init(_ pieces: [String]) { self.pieces = pieces }

    /// Waits (capped at 10 s) until `condition` holds.
    func wait(until condition: (Streaming) -> Bool) async throws {
        for _ in 0..<1000 where !condition(self) {
            try await Task.sleep(for: .milliseconds(10))  // timing-ok: polls for a condition, capped
        }
        #expect(condition(self), "Timed out waiting on the fake assistant")
    }

    func answer(_ question: Question) -> AsyncThrowingStream<String, any Error> {
        requests.withLock { $0 += 1 }
        let pieces = pieces
        return AsyncThrowingStream { continuation in
            let task = Task {
                for piece in pieces {
                    try? await Task.sleep(for: .milliseconds(20))  // timing-ok: paces the fake's output
                    if Task.isCancelled {
                        self.stopped.withLock { $0 = true }
                        return continuation.finish(throwing: CancellationError())
                    }
                    continuation.yield(piece)
                    self.written.withLock { $0 += 1 }
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

@Suite struct EarlyAnswerTests {
    @Test("Sent early, the answer is held and read in full later, from one request")
    func held() async throws {
        let model = Streaming(["It's ", "a pricing ", "page."])
        let question = Question(text: "What's this?")
        let early = EarlyAnswer(model, question: question)
        try await model.wait { $0.written.withLock { $0 } == 3 }  // the whole answer arrives before anyone reads it
        var text = ""
        for try await piece in early.answer(question) { text += piece }
        #expect(text == "It's a pricing page.")
        #expect(model.requests.withLock { $0 } == 1)
    }

    @Test("Asked a different question, it hands over nothing")
    func otherQuestion() async throws {
        let early = EarlyAnswer(Streaming(["Yes."]), question: Question(text: "Is it on?"))
        var pieces = 0
        for try await _ in early.answer(Question(text: "Is it off?")) { pieces += 1 }
        #expect(pieces == 0)
    }

    @Test("Dropped when the user talks on, the request stops")
    func cancel() async throws {
        let model = Streaming(Array(repeating: "word ", count: 50))
        let early = EarlyAnswer(model, question: Question(text: "Go"))
        try await model.wait { $0.written.withLock { $0 } > 0 }  // the request is under way
        early.cancel()
        try await model.wait { $0.stopped.withLock { $0 } }
    }
}

@Suite struct EarlyQuestionTests {
    @Test("The question asked early from a pause's transcript is the one the pipeline asks")
    func sameQuestion() async throws {
        let pipeline = Pipeline(speech: Untouchable())
        let edges = SpokenEdges(phrase: ["hey", "jarvis"])
        let routing = Routing(start: .wake)
        let heard = "Hey Jarvis, ask what's this error?"
        let early = pipeline.route(heard, place: .prose, edges: edges, routing: routing)
        let result = try await pipeline.run(
            testTone, context: Context(), mode: .dictate, edges: edges, routing: routing, transcript: heard)
        guard case .ask(let question) = early else {
            Issue.record("not a question")
            return
        }
        #expect(result.outcome == .ask(question))
    }
}
