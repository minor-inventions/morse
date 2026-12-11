import Foundation
import Synchronization
import Testing

@testable import MorseAgent
@testable import MorseCore
@testable import MorseLocator
@testable import MorseModels
@testable import MorseOverlay
@testable import MorseVoice

/// A model that writes `pieces`, waiting `gap` before each, then fails with `error` if set.
private struct FakeAssistant: Assistant {
    let name = "Fake"
    let pieces: [String]
    var gap: Duration = .zero
    var error: AssistantError?

    func answer(_ question: Question) -> AsyncThrowingStream<String, any Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                for piece in pieces {
                    if gap > .zero { try? await Task.sleep(for: gap) }
                    if Task.isCancelled { return continuation.finish(throwing: CancellationError()) }
                    continuation.yield(piece)
                }
                continuation.finish(throwing: error)
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

private struct ScriptedEvents: Assistant {
    let name = "Fake"
    let stream: AsyncThrowingStream<AssistantEvent, any Error>

    func events(_ question: Question) -> AsyncThrowingStream<AssistantEvent, any Error> { stream }
    func answer(_ question: Question) -> AsyncThrowingStream<String, any Error> {
        Issue.record("Expected the turn to read events")
        return AsyncThrowingStream { $0.finish() }
    }
}

/// Writes one sentence and the start of the next, then waits (up to 10 s) for the first one
/// to be played before writing the rest.
private final class HeldBackAssistant: Assistant {
    let name = "Fake"
    let output: FakeOutput
    let sawFirstSentencePlayed = Mutex(false)
    init(output: FakeOutput) { self.output = output }

    func answer(_ question: Question) -> AsyncThrowingStream<String, any Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                continuation.yield("First sentence here. Second")
                for _ in 0..<1000 where output.played.withLock({ $0.isEmpty }) {
                    try? await Task.sleep(for: .milliseconds(10))
                }
                sawFirstSentencePlayed.withLock { $0 = !output.played.withLock { $0.isEmpty } }
                continuation.yield(" one is slow to write.")
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

/// A voice that "says" each sentence as one sample per character.
private final class FakeVoice: TextToSpeech {
    let name = "Fake"
    let said = Mutex<[String]>([])
    func speak(_ sentence: String) async throws -> SpokenAudio {
        said.withLock { $0.append(sentence) }
        return SpokenAudio(samples: Array(repeating: 0.1, count: sentence.count), sampleRate: 24_000)
    }
}

/// Records what it was asked to play. `drain` waits until `release` (or `stop`), like a
/// long answer still playing.
private final class FakeOutput: AudioOutput {
    let played = Mutex<[Int]>([])
    let stops = Mutex(0)
    private let waiting = Mutex<[CheckedContinuation<Void, Never>]>([])
    let holds: Bool

    init(holds: Bool = false) { self.holds = holds }

    func play(_ audio: SpokenAudio) async throws { played.withLock { $0.append(audio.samples.count) } }
    func drain() async {
        guard holds else { return }
        await withCheckedContinuation { continuation in waiting.withLock { $0.append(continuation) } }
    }
    func stop() async {
        stops.withLock { $0 += 1 }
        release()
    }
    func release() {
        for continuation in waiting.withLock({ list in
            defer { list = [] }; return list
        }) { continuation.resume() }
    }
}

/// A mark already being looked up can finish after the user interrupts the answer.
private struct HeldResolver: Resolver {
    let name = "Held"
    let entered: AsyncStream<Void>.Continuation
    let released: AsyncStream<Void>

    func locate(_ reference: Reference, in scene: Scene) async -> Located? {
        entered.finish()
        for await _ in released {}
        return nil
    }
}

@MainActor
private final class SilentDrawing: Drawing {
    func show(_ marks: [Placement.Result]) {}
    func finish() {}
    func clear() {}
}

/// Records the steps a turn shows.
@MainActor
final class BoardRecorder: Board {
    var steps: [Visual.Step] = []
    var faded = false
    func show(_ step: Visual.Step) { steps.append(step) }
    func finish() {}
    func clear() {}
    func fade() { faded = true }
}

@Suite struct AssistantTurnTests {
    @Test("Each sentence is spoken in order, and the whole answer is kept for history")
    func speaksInOrder() async {
        let voice = FakeVoice()
        let output = FakeOutput()
        let timeline = TurnTimeline()
        let turn = AssistantTurn(
            assistant: FakeAssistant(pieces: ["It's a pricing ", "page. It lists ", "two plans."]), voice: voice,
            output: output, provider: "Fake", timeline: timeline)
        let answer = await turn.run(Question(text: "What's this?"))
        #expect(voice.said.withLock { $0 } == ["It's a pricing page.", "It lists two plans."])
        #expect(output.played.withLock { $0 } == [20, 19])
        #expect(answer.text == "It's a pricing page. It lists two plans.")
        #expect(answer.sentences == 2)
        #expect(answer.error == nil && !answer.stopped)
        #expect(answer.firstText != nil && answer.firstAudio != nil)
        #expect(timeline.milliseconds(from: .requestSent, to: .firstToken).map { $0 >= 0 } == true)
        #expect(timeline.milliseconds(from: .firstToken, to: .firstSentence).map { $0 >= 0 } == true)
    }

    @Test("Buffered early text is timed at arrival, then spoken when the turn reads it")
    func bufferedEarlyText() async throws {
        let lastSpeech = TurnTimeline.now - 1
        let sent = lastSpeech + 0.25
        let now = Mutex(lastSpeech + 0.30)
        let index = Mutex(0)
        let (buffered, didBuffer) = AsyncStream<Void>.makeStream()
        let stream = AsyncThrowingStream<AssistantEvent, any Error>(unfolding: {
            switch index.withLock({ index in
                defer { index += 1 }
                return index
            }) {
            case 0: return .text("")
            case 1:
                now.withLock { $0 = lastSpeech + 0.35 }
                return .text("It's a ")
            case 2:
                now.withLock { $0 = lastSpeech + 0.45 }
                return .text("pricing page.")
            default:
                // The producer has yielded the text before asking for the next event.
                didBuffer.finish()
                return nil
            }
        })
        let question = Question(text: "What's this?")
        let early = EarlyAnswer(
            ScriptedEvents(stream: stream), question: question, sent: sent, now: { now.withLock { $0 } })
        for await _ in buffered {}

        let rejected = TurnTimeline()
        _ = await AssistantTurn(
            assistant: early, voice: FakeVoice(), output: FakeOutput(), provider: "Fake", timeline: rejected
        ).run(Question(text: "What's that?"))
        #expect(rejected.time(.firstToken) == nil)

        let timeline = TurnTimeline()
        timeline.mark(.lastSpeech, at: lastSpeech)
        timeline.mark(.endDecided, at: lastSpeech + 0.60)
        timeline.mark(.requestSent, at: early.sent)
        timeline.sentEarly()
        let voice = FakeVoice()
        let output = FakeOutput()
        let turn = AssistantTurn(assistant: early, voice: voice, output: output, provider: "Fake", timeline: timeline)
        let consumed = Mutex<Double?>(nil)
        let answer = await turn.run(question) { event in
            if event == .firstText { consumed.withLock { $0 = TurnTimeline.now } }
        }
        let consumedAt = try #require(consumed.withLock { $0 })
        let record = timeline.record(brain: "Fake", voice: "Fake")
        let times = TurnTimes([record])
        #expect(record.stages["first token"] == 350)
        #expect(times.steps.first { $0.name == TurnTimes.brain }?.median == 100)
        #expect(try #require(timeline.time(.firstSentence)) >= consumedAt)
        #expect(consumedAt >= lastSpeech + 1)
        let audioAt = try #require(timeline.time(.firstAudio))
        #expect(record.wait == Int(((audioAt - lastSpeech) * 1000).rounded()))
        #expect(answer.text == "It's a pricing page.")
        #expect(voice.said.withLock { $0 } == ["It's a pricing page."])
    }

    @Test("The first sentence plays while the model is still writing the rest")
    func speaksBeforeTheEnd() async {
        // The model holds back the rest of its answer until the first sentence has played,
        // so the turn only finishes if it speaks early. No stopwatch: a busy Mac can't fail it.
        let output = FakeOutput()
        let model = HeldBackAssistant(output: output)
        let turn = AssistantTurn(assistant: model, voice: FakeVoice(), output: output, provider: "Fake")
        let answer = await turn.run(Question(text: "Go"))
        #expect(model.sawFirstSentencePlayed.withLock { $0 })
        #expect(answer.sentences == 2)
    }

    @Test("Stopping mid-answer stops the output at once and speaks nothing more")
    func stop() async throws {
        let voice = FakeVoice()
        let output = FakeOutput(holds: true)
        let turn = AssistantTurn(
            assistant: FakeAssistant(pieces: ["One. ", "Two. ", "Three. ", "Four. "], gap: .milliseconds(300)),
            voice: voice, output: output, provider: "Fake")
        let running = Task { await turn.run(Question(text: "Count")) }
        // Stop once the first sentence is out; the rest is still 300 ms per piece away.
        for _ in 0..<1000 where voice.said.withLock({ $0.isEmpty }) { try await Task.sleep(for: .milliseconds(10)) }
        running.cancel()
        let answer = await running.value
        #expect(answer.stopped)
        #expect(output.stops.withLock { $0 } >= 1)
        let spokenAtStop = voice.said.withLock { $0.count }
        #expect(spokenAtStop < 4)
        try await Task.sleep(for: .milliseconds(700))
        #expect(voice.said.withLock { $0.count } == spokenAtStop)
    }

    @MainActor
    @Test(
        "A cut-off answer finishing after a follow-up keeps history and the latest board in request order",
        .timeLimit(.minutes(1)))
    func interruptedCompletionOrder() async {
        var conversation = Conversation(at: 0)
        var previous = Visual.Builder()
        _ = previous.add([.board(.flow, title: "Previous", unit: nil), .node(id: "a", label: "Start")])
        conversation.board = previous
        let (entered, entry) = AsyncStream<Void>.makeStream()
        let (released, release) = AsyncStream<Void>.makeStream()
        let (spoken, speech) = AsyncStream<Void>.makeStream()
        let board = BoardRecorder()
        let first = AssistantTurn(
            assistant: FakeAssistant(pieces: ["[[circle \"Export\"]] Start here."]),
            voice: FakeVoice(), output: FakeOutput(), provider: "Fake", drawing: SilentDrawing(), board: board,
            locator: Locator(resolvers: [HeldResolver(entered: entry, released: released)], threshold: 0.7),
            carried: .init(board: previous, keep: true))
        let screen = Screen(app: "Test")
        let firstTurn = conversation.beginTurn()
        let running = Task {
            await first.run(Question(text: "first", screen: screen)) { event in
                if case .sentence = event { speech.finish() }
            }
        }
        defer { release.finish(); running.cancel() }
        var lookup = entered.makeAsyncIterator()
        var playback = spoken.makeAsyncIterator()
        _ = await lookup.next()
        _ = await playback.next()
        running.cancel()

        let second = AssistantTurn(
            assistant: FakeAssistant(pieces: ["[[board flow \"Current\"]] [[node b \"Next\"]] Try this."]),
            voice: FakeVoice(), output: FakeOutput(), provider: "Fake", board: board,
            carried: .init(board: conversation.board, keep: true))
        let secondTurn = conversation.beginTurn()
        let next = await second.run(Question(text: "second"))
        conversation.add("second", next, at: 2, from: secondTurn)
        #expect(conversation.board?.title == "Current")

        release.finish()
        let stopped = await running.value
        #expect(stopped.stopped)
        #expect(stopped.heard == "Start here.")
        conversation.add("first", stopped, at: 3, from: firstTurn)
        #expect(conversation.history.map(\.question) == ["first", "second"])
        #expect(conversation.history.first?.answer == "Start here. (interrupted)")
        #expect(conversation.board?.title == "Current")
    }

    @MainActor
    @Test("A late board carries forward only if the newer answer showed no board", arguments: [true, false])
    func lateBoard(newerDrew: Bool) async {
        var conversation = Conversation(at: 0)
        let first = conversation.beginTurn()
        let second = conversation.beginTurn()
        let old = AssistantTurn(
            assistant: FakeAssistant(pieces: ["[[board flow \"Earlier\"]] [[node a \"Start\"]] Start here."]),
            voice: FakeVoice(), output: FakeOutput(), provider: "Fake", board: BoardRecorder())
        let later = AssistantTurn(
            assistant: FakeAssistant(pieces: [
                newerDrew ? "[[board flow \"Later\"]] [[node b \"Next\"]] Next." : "Next."
            ]),
            voice: FakeVoice(), output: FakeOutput(), provider: "Fake", board: BoardRecorder())

        let earlierAnswer = await old.run(Question(text: "earlier"))
        let laterAnswer = await later.run(Question(text: "later"))
        conversation.add("later", laterAnswer, at: 2, from: second)
        conversation.add("earlier", earlierAnswer, at: 3, from: first)
        #expect(conversation.board?.title == (newerDrew ? "Later" : "Earlier"))
    }

    @Test("A failed model says so out loud, after whatever it had already said")
    func errorSpoken() async {
        let voice = FakeVoice()
        let turn = AssistantTurn(
            assistant: FakeAssistant(pieces: ["Half an answer"], error: .unreachable), voice: voice,
            output: FakeOutput(),
            provider: "the server on this Mac")
        let answer = await turn.run(Question(text: "Hi"))
        #expect(answer.error == .unreachable)
        #expect(voice.said.withLock { $0 } == ["Half an answer", "I couldn't reach the server on this Mac."])
    }

    @Test("A question and its answer are one history entry, and old history files still load")
    func history() throws {
        var recent = RecentDictations()
        recent.add("What's on my screen?", app: "Safari", answer: "A pricing page with two plans.")
        let entry = try #require(recent.entries.first)
        #expect(entry.text == "What's on my screen?")
        #expect(entry.answer == "A pricing page with two plans.")
        let round = try JSONDecoder().decode(
            [RecentDictations.Entry].self, from: JSONEncoder().encode(recent.entries))
        #expect(round == recent.entries)

        let old = #"[{"id":1,"text":"Hello","app":"Notes","date":0}]"#
        let loaded = try JSONDecoder().decode([RecentDictations.Entry].self, from: Data(old.utf8))
        #expect(loaded.first?.answer == nil)
    }
}
