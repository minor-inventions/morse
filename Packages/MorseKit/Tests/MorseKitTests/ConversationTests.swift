import Foundation
import Synchronization
import Testing

@testable import MorseAgent
@testable import MorseCore
@testable import MorseModels
@testable import MorseOverlay
@testable import MorseVoice
@testable import MorseWake

/// A brain that writes `pieces`, then ends.
private struct ScriptedBrain: Assistant {
    let name = "Scripted"
    let pieces: [String]

    func answer(_ question: Question) -> AsyncThrowingStream<String, any Error> {
        AsyncThrowingStream { continuation in
            for piece in pieces { continuation.yield(piece) }
            continuation.finish()
        }
    }
}

/// One sample per character.
private struct CountingVoice: TextToSpeech {
    let name = "Counting"
    func speak(_ sentence: String) async throws -> SpokenAudio {
        SpokenAudio(samples: Array(repeating: 0.1, count: sentence.count), sampleRate: 24_000)
    }
}

/// Plays the first `plays` sentences at once; the next one never starts, until stopped.
private final class StallingOutput: AudioOutput {
    let plays: Int
    let count = Mutex(0)
    init(plays: Int = .max) { self.plays = plays }
    func play(_ audio: SpokenAudio) async throws {}
    func play(_ audio: SpokenAudio, started: @escaping @Sendable () -> Void) async throws {
        let n = count.withLock { count in
            count += 1
            return count
        }
        guard n <= plays else {
            while !Task.isCancelled { try? await Task.sleep(for: .milliseconds(5)) }
            return
        }
        started()
    }
    func drain() async {}
    func stop() async {}
}

@Suite struct ClosersTests {
    @Test("Thanks, that's all, never mind and stop end it, alone or after filler")
    func closers() {
        for text in [
            "Thanks.", "thank you", "That's all!", "never mind", "Stop.", "Okay, thanks", "great that's it",
            "Goodbye", "no that's all", "Thanks, Morse",
        ] {
            #expect(Closers.kind(text) == .closer, "\(text)")
        }
    }

    @Test("A question that happens to hold one is answered")
    func questions() {
        for text in [
            "Thanks, now how do I export it?", "Don't stop", "why does it stop", "what is it",
            "Yes", "Sure, do the second one",
        ] {
            #expect(Closers.kind(text) == nil, "\(text)")
        }
    }

    @Test("Listening noises alone aren't a turn")
    func backchannels() {
        for text in ["Mm-hmm.", "mhm", "uh huh", "Okay.", "okay okay", "Got it.", "right", "", "  "] {
            #expect(Closers.kind(text) == .backchannel, "\(text)")
        }
        #expect(Closers.kind("okay and then what") == nil)
    }
}

@Suite struct FollowUpTests {
    @Test("Speech for 300 ms starts the turn, from when it began")
    func starts() {
        var window = FollowUp(opened: 0)
        #expect(window.heard(loudness: 0.2, at: 1.0) == nil)
        #expect(window.heard(loudness: 0.2, at: 1.1) == nil)
        #expect(window.heard(loudness: 0.2, at: 1.2) == .start(at: 0.9))
    }

    @Test("A cough or a click doesn't; the window passes after 8 s")
    func expires() {
        #expect(FollowUp.window == 8)
        var window = FollowUp(opened: 0)
        #expect(window.heard(loudness: 0.2, at: 1.0) == nil)
        #expect(window.heard(loudness: 0.001, at: 1.1) == nil)
        #expect(window.heard(loudness: 0.2, at: 1.2) == nil)
        #expect(window.heard(loudness: 0.001, at: 7.9) == nil)
        #expect(window.heard(loudness: 0.001, at: 8.0) == .expire)
    }

    @Test("Speech much quieter than the user's last turn, like a TV across the room, doesn't count")
    func quieter() {
        var window = FollowUp(opened: 0, userLevel: 0.4)
        #expect(window.speaking == 0.1)
        for t in stride(from: 0.1, through: 2.0, by: 0.1) { #expect(window.heard(loudness: 0.05, at: t) == nil) }
        #expect(window.heard(loudness: 0.12, at: 2.1) == nil)
        #expect(window.heard(loudness: 0.12, at: 2.2) == nil)
        #expect(window.heard(loudness: 0.12, at: 2.3) != nil)
    }
}

@Suite struct ConversationTests {
    private func answer(_ heard: String, stopped: Bool = false, passed: Bool = false) -> AssistantTurn.Answer {
        var answer = AssistantTurn.Answer()
        answer.heard = heard
        answer.stopped = stopped
        answer.passed = passed
        return answer
    }

    @Test("History is the newest six exchanges, whole, under about 3,000 tokens")
    func trims() {
        #expect(Conversation.sent == 6 && Conversation.tokens == 3_000)
        var conversation = Conversation(at: 0)
        for n in 1...9 {
            let turn = conversation.beginTurn()
            conversation.add("q\(n)", answer("a\(n)"), at: Double(n), from: turn)
        }
        #expect(conversation.history.map(\.question) == ["q4", "q5", "q6", "q7", "q8", "q9"])
        let long = String(repeating: "word ", count: 1_000)  // ~1,250 tokens each
        for n in 10...12 {
            let turn = conversation.beginTurn()
            conversation.add("q\(n)", answer(long), at: Double(n), from: turn)
        }
        #expect(conversation.history.map(\.question) == ["q11", "q12"])
        #expect(conversation.exchanges.count == 12)
    }

    @Test("An answer cut off says so; one cut off before a word still counts; a pass isn't kept")
    func interrupted() {
        var conversation = Conversation(at: 0)
        let turns = (1...3).map { _ in conversation.beginTurn() }
        conversation.add("q1", answer("It has two plans.", stopped: true), at: 1, from: turns[0])
        conversation.add("q2", answer("", stopped: true), at: 2, from: turns[1])
        conversation.add("q3", answer("", passed: true), at: 3, from: turns[2])
        #expect(conversation.exchanges.map(\.answer) == ["It has two plans. (interrupted)", "(interrupted)"])
    }

    @Test(
        "An interrupted answer carries into a follow-up only in its own conversation",
        arguments: [true, false], [true, false])
    func interruptedCompletion(sameConversation: Bool, canvas: Bool) {
        var conversation = Conversation(at: 0)
        let turn = conversation.beginTurn()
        if !sameConversation { conversation = Conversation(at: 0) }
        var stopped = answer("First, the overview.", stopped: true)
        var board = Visual.Builder()
        _ = board.add([.board(.flow, title: "Overview", unit: nil), .node(id: "a", label: "Start")])
        stopped.board = canvas ? nil : board
        stopped.boardPieces = canvas ? 0 : 1
        stopped.canvas = canvas

        conversation.add("What am I looking at?", stopped, at: 1, from: turn)
        let followUp = conversation.question("What comes next?", screen: nil, capabilities: Capabilities())
        let exchange = Exchange(question: "What am I looking at?", answer: "First, the overview. (interrupted)")
        #expect(followUp.history == (sameConversation ? [exchange] : []))
        #expect(conversation.board?.kind == (sameConversation && !canvas ? .flow : nil))
        #expect(conversation.page == (sameConversation && canvas))
        #expect(conversation.active == (sameConversation ? 1 : 0))
    }

    @Test("Stopping before the answer starts keeps the pictures from the previous turn")
    func interruptedBeforeAnswering() {
        var conversation = Conversation(at: 0)
        var board = Visual.Builder()
        _ = board.add([.board(.flow, title: "Overview", unit: nil), .node(id: "a", label: "Start")])
        conversation.board = board
        conversation.page = true

        let turn = conversation.beginTurn()
        conversation.add("Another question", answer("", stopped: true), at: 1, from: turn)
        #expect(conversation.history.last?.answer == "(interrupted)")
        #expect(conversation.board?.kind == .flow)
        #expect(conversation.page)
    }

    @Test("The screen goes with the newest question only, and once if it hasn't changed")
    func screen() {
        let screen = Screen(app: "Safari", title: "Pricing", elements: [])
        var conversation = Conversation(at: 0)
        let turn = conversation.beginTurn()
        let first = conversation.question("What's this?", screen: screen, capabilities: Capabilities())
        #expect(first.history.isEmpty && !first.screenUnchanged)
        conversation.add("What's this?", answer("A pricing page."), at: 1, from: turn)
        let second = conversation.question("Which is cheaper?", screen: screen, capabilities: Capabilities())
        #expect(second.screenUnchanged)
        #expect(second.history == [Exchange(question: "What's this?", answer: "A pricing page.")])
        #expect(AssistantPrompt.said(second).hasPrefix("(The screen hasn't changed"))
        #expect(!AssistantPrompt.said(second).contains("<screen>"))
        var other = screen
        other.title = "Checkout"
        #expect(!conversation.question("And now?", screen: other, capabilities: Capabilities()).screenUnchanged)
    }

    @Test("Idle five minutes or twenty exchanges ends it")
    func ends() {
        var conversation = Conversation(at: 0)
        #expect(conversation.over(at: 299) == nil)
        #expect(conversation.over(at: 300) == .idle)
        for n in 1...20 {
            let turn = conversation.beginTurn()
            conversation.add("q", answer("a"), at: Double(n), from: turn)
        }
        #expect(conversation.over(at: 21) == .full)
    }
}

@Suite struct ConversationPromptTests {
    private let history = [
        Exchange(question: "What's a fridge?", answer: "[[board flow \"Fridge\"]] [[node c \"Compressor\"]] It cools."),
        Exchange(question: "And the coils?", answer: "They let heat out."),
    ]

    @Test("Anthropic: system cached, earlier turns as messages, a breakpoint after the last")
    func anthropic() throws {
        var question = Question(text: "Why is it loud?")
        question.history = history
        let body = AnthropicAssistant(model: "claude-haiku-5-5", key: "k").body(question)
        let system = try #require((body["system"] as? [[String: Any]])?.first)
        #expect((system["text"] as? String)?.contains("[[pass]]") == true)
        #expect((system["cache_control"] as? [String: String]) == ["type": "ephemeral"])
        let messages = try #require(body["messages"] as? [[String: Any]])
        #expect(messages.map { $0["role"] as? String } == ["user", "assistant", "user", "assistant", "user"])
        #expect(messages[1]["content"] as? String == history[0].answer)
        let last = try #require(messages[3]["content"] as? [[String: Any]])
        #expect(last[0]["text"] as? String == "They let heat out.")
        #expect((last[0]["cache_control"] as? [String: String]) == ["type": "ephemeral"])
    }

    @Test("OpenAI-compatible: system, earlier turns, then the question; one-shot is unchanged")
    func openAI() throws {
        var question = Question(text: "Why is it loud?")
        question.history = history
        let assistant = OpenAICompatibleAssistant(
            baseURL: URL(string: "http://127.0.0.1:1")!, model: "m", key: nil, provider: "x")
        let messages = try #require(assistant.body(question)["messages"] as? [[String: Any]])
        #expect(messages.map { $0["role"] as? String } == ["system", "user", "assistant", "user", "assistant", "user"])
        #expect(messages.last?["content"] as? String == "Why is it loud?")
        let alone = try #require(assistant.body(Question(text: "Hi"))["messages"] as? [[String: Any]])
        #expect(alone.count == 2)
    }

    @Test("The brain is told never to say the wake phrase, and how to pass")
    func prompt() {
        #expect(AssistantPrompt.conversation.contains("wake phrase"))
        #expect(!AssistantPrompt.conversation.lowercased().contains("jarvis"))
        #expect(AssistantPrompt.prompt(Question(text: "q")).hasSuffix(AssistantPrompt.conversation))
    }
}

@Suite struct SelfWakeTests {
    @Test("A wake while Morse's own sentence says the phrase's last word is its own")
    func own() {
        let phrase = ["hey", "jarvis"]
        #expect(SelfWake.isOwn(playing: ["Say hey Jarvis to start."], phrase: phrase))
        #expect(SelfWake.isOwn(playing: ["Jarvis is the name.", "It's short."], phrase: phrase))
        #expect(!SelfWake.isOwn(playing: ["Jarvis is the name.", "It's short.", "Really."], phrase: phrase))
        #expect(!SelfWake.isOwn(playing: ["Hey Travis."], phrase: phrase))
        #expect(!SelfWake.isOwn(playing: [], phrase: phrase))
    }
}

@Suite struct ConversationTurnTests {
    private func run(
        _ pieces: [String], output: StallingOutput = StallingOutput(), carried: AssistantTurn.Carried = .init()
    )
        async -> AssistantTurn.Answer
    {
        let turn = AssistantTurn(
            assistant: ScriptedBrain(pieces: pieces), voice: CountingVoice(), output: output, provider: "x",
            carried: carried)
        return await turn.run(Question(text: "q"))
    }

    @Test("What was heard keeps the board's tags and drops the marks")
    func heard() async {
        let answer = await run([
            "[[board flow \"Fridge\"]] [[node c \"Compressor\"]] A pump squeezes gas. [[circle \"Export\"]] Then it cools."
        ])
        #expect(
            answer.heard == "[[board flow \"Fridge\"]] [[node c \"Compressor\"]] A pump squeezes gas. Then it cools.")
        #expect(answer.board?.kind == .flow)
        #expect(!answer.passed)
    }

    @Test("Stopped part-way, only the sentences that started playing were heard")
    func stopped() async {
        let output = StallingOutput(plays: 1)
        let turn = AssistantTurn(
            assistant: ScriptedBrain(pieces: ["One is short. Two is longer than one. Three."]), voice: CountingVoice(),
            output: output, provider: "x")
        let running = Task { await turn.run(Question(text: "q")) }
        // Until the second sentence is waiting to play, however busy the machine is.
        for _ in 0..<2000 where output.count.withLock({ $0 }) < 2 { try? await Task.sleep(for: .milliseconds(5)) }
        running.cancel()
        let answer = await running.value
        #expect(answer.stopped)
        #expect(answer.heard == "One is short.")
    }

    @Test("Only [[pass]] is a pass, and nothing is said")
    func pass() async {
        let answer = await run(["[[pa", "ss]]"])
        #expect(answer.passed && answer.text.isEmpty)
        #expect(!(await run(["[[pass]] Sure, here it is."])).passed)
    }

    @Test("A follow-up's pieces add to the board that's up; its own board replaces it")
    func carries() async {
        let first = await run(["[[board flow \"Clouds\"]] [[node a \"AWS\"]] Amazon is first."])
        let board = BoardRecorder()
        let turn = AssistantTurn(
            assistant: ScriptedBrain(pieces: ["[[node o \"Oracle\"]] [[edge a o]] Then Oracle."]),
            voice: CountingVoice(), output: StallingOutput(), provider: "x", board: board,
            carried: .init(board: first.board, keep: true))
        let second = await turn.run(Question(text: "add Oracle"))
        #expect(second.boardPieces == 2)
        let steps = await board.steps
        #expect(steps.first?.pieces == [.node(id: "o", label: "Oracle"), .edge(from: "a", to: "o", label: nil)])
        #expect(steps.first?.fresh == false)

        var builder = second.board!.carried()
        let fresh = builder.add([.board(.timeline, title: "Years", unit: nil), .event(when: "2006", what: "S3")])
        #expect(fresh?.fresh == true && fresh?.kind == .timeline)
        #expect(builder.add([.board(.chart, title: "Again", unit: nil)]) == nil)
        #expect(builder.dropped == 1)
    }

    @Test("Board tags write back the way the brain wrote them")
    func written() {
        let tags: [Visual.Tag] = [
            .board(.chart, title: "Revenue", unit: "million"), .bar(label: "2024", value: 12.5),
            .bar(label: "2025", value: 14), .edge(from: "a", to: "b", label: "say \"hi\""), .step(2),
        ]
        #expect(
            tags.map(\.written) == [
                "[[board chart \"Revenue\" \"million\"]]", "[[bar \"2024\" 12.5]]", "[[bar \"2025\" 14]]",
                "[[edge a b \"say 'hi'\"]]", "[[step 2]]",
            ])
        for tag in tags.dropLast() { #expect(Visual.Tag(parsing: String(tag.written.dropFirst(2).dropLast(2))) != nil) }
    }
}

@MainActor
@Suite(.timeLimit(.minutes(1))) struct HeldPicturesTests {
    @Test("Held, the board stays after speaking; released, it leaves on time; a fresh board replaces it")
    func board() async throws {
        let canvas = FakeBoardCanvas()
        let stage = BoardStage(canvas: canvas, linger: .milliseconds(20))
        stage.hold()
        stage.show(Visual.Step(kind: .flow, title: "T", pieces: [.node(id: "a", label: "A")]))
        stage.finish()
        try await Task.sleep(for: .milliseconds(60))
        #expect(canvas.calls == [.show(steps: 1)])
        stage.show(Visual.Step(kind: .flow, title: "T", pieces: [.node(id: "b", label: "B")]))
        #expect(stage.layout?.steps == 2)
        stage.show(Visual.Step(kind: .chart, title: "New", pieces: [.bar(label: "x", value: 1)], fresh: true))
        #expect(stage.layout?.kind == .chart && stage.layout?.steps == 1)
        stage.release()
        for _ in 0..<400 where canvas.calls.last != .fade { try await Task.sleep(for: .milliseconds(5)) }
        #expect(canvas.calls.last == .fade)
    }

    @Test("Held, the page stays; a later answer's page replaces it")
    func page() async throws {
        let canvas = FakePageCanvas()
        let stage = PageStage(canvas: canvas, linger: .milliseconds(20), every: .milliseconds(5))
        stage.hold()
        stage.open("One")
        stage.finish()
        try await Task.sleep(for: .milliseconds(60))
        #expect(canvas.calls == [.open("One")])
        stage.light(1)
        stage.open("Two")
        #expect(canvas.calls == [.open("One"), .light(1), .clear, .open("Two")])
        stage.release()
        stage.finish()
        for _ in 0..<400 where canvas.calls.last != .fade { try await Task.sleep(for: .milliseconds(5)) }
        #expect(canvas.calls.last == .fade)
    }
}
