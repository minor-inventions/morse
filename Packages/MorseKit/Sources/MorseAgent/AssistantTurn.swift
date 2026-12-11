import Foundation
import MorseCore
import MorseLocator
import MorseModels
import MorseOverlay
import MorseVoice
import Synchronization

/// One question, answered out loud: the model's answer streams in, is cut into
/// sentences, and each is spoken as soon as it's whole, while the model writes the next
/// (docs/adr/0023-the-assistant-is-a-chain-of-replaceable-stages-i.md). The glue between
/// Think (`Assistant`), Speak (`TextToSpeech`, `AudioOutput`) and Draw (`Drawing`): the
/// marks ride in the same stream, come out before anything is spoken, and each sentence's
/// marks are drawn as that sentence starts to play
/// (docs/adr/0028-morse-draws-on-the-screen-in-a-click-through-ove.md). Each mark names a
/// thing, and the `Locator` finds it while the voice is being made
/// (docs/adr/0032-the-talker-talks-the-locator-locates-marks-name.md): speech never waits for it, and
/// a mark found after its sentence is over is dropped. Board tags ride the same stream
/// and each sentence's new pieces go on the board as it starts
/// (docs/adr/0036-morse-draws-new-pictures-on-a-board-of-its-own-f.md); an answer draws a
/// board or marks, never both, whichever comes first. A strong cloud brain may write a page
/// for the canvas instead (`Page`): it opens the moment its tag is read, the page is written
/// into it while the intro is spoken, and later sentences light up its parts.
///
/// Stopping is cancelling the task running `run`: the request is dropped, nothing more is
/// synthesized, the output stops and the marks go at once.
public struct AssistantTurn: Sendable {
    public let assistant: any Assistant
    public let voice: any TextToSpeech
    public let output: any AudioOutput
    /// Who answers, for the spoken error: "OpenAI", "the server on this Mac".
    public let provider: String
    /// Where marks go; nil draws nothing (the marks are still never spoken).
    public let drawing: (any Drawing)?
    /// Where a new picture goes; nil draws none (its tags are still never spoken).
    public let board: (any Board)?
    /// Where a page goes; nil shows none (the page is still never spoken). Only passed for
    /// questions that may have one (`Question.canvas`).
    public let page: (any Page)?
    /// What finds each mark's target.
    public let locator: Locator
    /// Keeps every mark's trip for the debug snapshot; nil keeps nothing.
    public let log: PointingLog?
    /// Gets the turn's last four stages: sent, first token, first sentence, first audio.
    public let timeline: TurnTimeline?
    /// Speak the first clause as soon as it's whole (`Sentences.firstClause`).
    public let firstClause: Bool
    /// What the conversation's last answer left up (ADR 0040): its board, which this answer's
    /// pieces add to, and whether its page is up for this answer's `[[step n]]`.
    public let carried: Carried
    /// Runs the tools the brain calls (ADR 0043); nil runs none. Only passed for questions
    /// that offer Do capabilities (`Actions.for`).
    public let actions: Actions?

    public init(
        assistant: any Assistant, voice: any TextToSpeech, output: any AudioOutput, provider: String,
        drawing: (any Drawing)? = nil, board: (any Board)? = nil, page: (any Page)? = nil, locator: Locator = .standard,
        log: PointingLog? = nil,
        timeline: TurnTimeline? = nil, firstClause: Bool = true, carried: Carried = Carried(),
        actions: Actions? = nil
    ) {
        self.actions = actions
        self.carried = carried
        self.timeline = timeline
        self.firstClause = firstClause
        self.assistant = assistant
        self.voice = voice
        self.output = output
        self.provider = provider
        self.drawing = drawing
        self.board = board
        self.page = page
        self.locator = locator
        self.log = log
    }

    /// Moments the app shows: the pill goes from looking to answering at `.speaking`.
    public enum Event: Sendable, Equatable {
        /// The turn read the model's first words.
        case firstText
        /// The first sentence started playing.
        case speaking
        /// A sentence started playing: its words, for the self-wake guard (ADR 0040). Never logged.
        case sentence(String)
    }

    /// Asks, speaks, and returns when the last sentence has played or the turn was
    /// stopped. `start`: when the question ended (key release), for the timings.
    public func run(
        _ question: Question, from start: ContinuousClock.Instant = .now,
        events: @escaping @Sendable (Event) -> Void = { _ in }
    ) async -> Answer {
        let answer = Mutex(Answer())
        let (sentences, feed) = AsyncStream<Said>.makeStream()
        let output = output
        let drawing = drawing
        let over = Stopped()
        // Text is read off the picture while the brain thinks.
        let locator = locator
        let screen = drawing == nil ? nil : question.screen
        let log = log
        let placement = Task<Placement?, Never> {
            guard let screen else { return nil }
            let scene = await Scene.prepare(screen)
            log?.scene(scene)
            return Placement(scene: scene, locator: locator)
        }
        log?.screen(question.screen)
        // The page's open, writes and lights reach the canvas in one queue, in order.
        let pages = PageFeed(page: page)
        await withTaskCancellationHandler {
            async let spoken: Void = speak(
                sentences, over: over, pages: pages, start: start, answer: answer, events: events)
            await think(
                question, into: feed, pages: pages, placement: placement, start: start, answer: answer, events: events)
            feed.finish()
            await spoken
        } onCancel: {
            over.set()
            feed.finish()
            Task { await output.stop() }
            if let drawing { Task { @MainActor in drawing.clear() } }
            pages.stop()
            // A conversation's pictures stay for the next question (ADR 0040).
            guard !carried.keep else { return }
            if let board { Task { @MainActor in board.clear() } }
            if let page { Task { @MainActor in page.clear() } }
        }
        return answer.withLock { answer in
            if Task.isCancelled { answer.stopped = true }
            return answer
        }
    }

    /// What an answer draws: the first of a board, marks or a page wins.
    enum Drawn { case nothing, marks, board, canvas }

    /// The model's answer, cut into sentences for `speak`. Each sentence's marks start
    /// being found the moment the sentence is whole, alongside its voice.
    private func think(
        _ question: Question, into feed: AsyncStream<Said>.Continuation, pages: PageFeed,
        placement: Task<Placement?, Never>,
        start: ContinuousClock.Instant, answer: borrowing Mutex<Answer>, events: @Sendable (Event) -> Void
    ) async {
        var cutter = MarkedSentences(firstClause: firstClause)
        var builder = carried.board?.carried() ?? Visual.Builder()
        var drawn = Drawn.nothing
        var raw = Raw()
        defer {
            answer.withLock { [builder, raw] in
                $0.board = builder; $0.passed = raw.passed
            }
        }
        let log = log
        let timeline = timeline
        // Counts sentences the way `speak` does, so the log knows which ones drew.
        var said = 0
        // The canvas opens the moment its tag is read, and the page goes to it as written.
        func write() {
            if let title = cutter.takeCanvas(), page != nil, drawn == .nothing {
                drawn = .canvas
                answer.withLock { $0.canvas = true }
                pages.yield(.open(title))
            }
            let html = cutter.takePage()
            guard drawn == .canvas, !html.isEmpty else { return }
            answer.withLock { $0.pageCharacters += html.count }
            pages.yield(.write(html))
        }
        func send(_ sentences: [MarkedSentences.Sentence]) {
            write()
            for sentence in sentences {
                if !sentence.text.isEmpty { timeline?.mark(.firstSentence) }
                said += 1
                let index = said
                answer.withLock { answer in
                    guard !sentence.text.isEmpty else { return }
                    answer.text += answer.text.isEmpty ? sentence.text : " " + sentence.text
                }
                var said = Said(sentence: sentence)
                let canvasTags = sentence.visuals.filter(\.isCanvas)
                let lit = drawn == .canvas || (drawn == .nothing && carried.page && page != nil)
                for case .step(let n) in canvasTags where lit { said.light = n }
                if !lit {
                    answer.withLock {
                        $0.droppedBoard += canvasTags.filter { if case .step = $0 { true } else { false } }.count
                    }
                }
                let boardTags = sentence.visuals.filter { !$0.isCanvas }
                if drawn == .canvas, !boardTags.isEmpty {
                    answer.withLock { $0.droppedBoard += boardTags.count }
                } else if !boardTags.isEmpty {
                    let before = builder.dropped
                    let step = builder.add(boardTags)
                    var dropped = builder.dropped - before
                    if let step, board != nil, drawn != .marks {
                        drawn = .board
                        said.step = step
                    } else if let step {
                        dropped += step.pieces.count
                    }
                    answer.withLock { $0.droppedBoard += dropped }
                }
                // A board or page is up: marks in the same answer are dropped.
                let other = drawn == .board || drawn == .canvas
                if other, !sentence.marks.isEmpty {
                    answer.withLock { [count = sentence.marks.count] in $0.droppedMarks += count }
                }
                let marks = other ? [] : sentence.marks
                if drawing != nil, !marks.isEmpty {
                    // Pointing at the screen: the conversation's board goes (ADR 0040).
                    if drawn == .nothing, carried.board?.kind != nil, let board { Task { @MainActor in board.fade() } }
                    drawn = .marks
                    said.marks = Task {
                        guard let placement = await placement.value else { return [] }
                        var results: [Placement.Result] = []
                        for mark in marks {
                            let trace = await placement.trace(mark)
                            log?.add(trace, sentence: index)
                            if let result = trace.result { results.append(result) }
                        }
                        return results
                    }
                } else {
                    answer.withLock { $0.droppedMarks += marks.count }
                }
                feed.yield(said)
            }
            write()
        }
        defer { answer.withLock { $0.droppedMarks += cutter.dropped } }
        // Tool calls arrive whole at the end of a reply and run after its text is out. A search's
        // results go back to the brain for one more reply, which answers from them (ADR 0043).
        var asked = question
        do {
            timeline?.mark(.requestSent)
            while true {
                var calls: [ToolCall] = []
                var wrote = ""
                for try await event in assistant.events(asked) {
                    guard case .text(let piece) = event else {
                        if case .toolCall(let call) = event { calls.append(call) }
                        continue
                    }
                    raw.add(piece)
                    wrote += piece
                    let first = answer.withLock { answer in
                        guard answer.firstText == nil, !piece.isEmpty else { return false }
                        answer.firstText = start.duration(to: .now)
                        return true
                    }
                    if first {
                        timeline?.mark(
                            .firstToken,
                            at: (assistant as? EarlyAnswer)?.firstTextArrival(for: asked) ?? TurnTimeline.now)
                        events(.firstText)
                    }
                    send(cutter.add(piece))
                }
                send(cutter.finish())
                let round = await act(calls, after: wrote, into: feed, answer: answer)
                guard let round, asked.round == nil else { break }
                answer.withLock { [dropped = cutter.dropped] in $0.droppedMarks += dropped }
                cutter = MarkedSentences()
                asked.round = round
            }
        } catch {
            guard !Task.isCancelled, !(error is CancellationError) else { return }
            send(cutter.finish())
            let failure = error as? AssistantError ?? .cutOff
            answer.withLock { $0.error = failure }
            feed.yield(Said(sentence: MarkedSentences.Sentence(failure.spoken(provider: provider))))
        }
    }

    /// Speaks each sentence as it comes, synthesizing the next while one plays, and draws
    /// its marks as it starts, or as soon as they're found while it's still playing.
    private func speak(
        _ sentences: AsyncStream<Said>, over: Stopped, pages: PageFeed, start: ContinuousClock.Instant,
        answer: borrowing Mutex<Answer>, events: @escaping @Sendable (Event) -> Void
    ) async {
        // The voice's sample rate, once it has spoken.
        var rate: Double?
        let playing = Playing()
        var pending: [(index: Int, task: Task<[Placement.Result], Never>, count: Int)] = []
        var index = 0
        for await said in sentences {
            guard !Task.isCancelled else { break }
            index += 1
            playing.said(index, said.sentence)
            if let marks = said.marks { pending.append((index, marks, said.sentence.marks.count)) }
            let drawing = draw(said, sentence: index, playing: playing, pages: pages, unless: over)
            let said = Speakable.text(said.sentence.text)
            let draw: @Sendable () -> Void = { [said] in
                if !said.isEmpty { events(.sentence(said)) }
                drawing()
            }
            if said.isEmpty {
                // Marks written after the last word: drawn in turn, once what's queued has
                // played (a one-sample silence behind it), or now if nothing has been.
                if let rate {
                    try? await output.play(SpokenAudio(samples: [0], sampleRate: rate), started: draw)
                } else {
                    draw()
                }
                continue
            }
            // In pieces as the voice makes them (a cloud voice streams): the first plays at
            // once, and the marks go with it.
            var began = false
            do {
                for try await audio in voice.stream(said) {
                    guard !Task.isCancelled else { break }
                    guard !audio.samples.isEmpty else { continue }
                    rate = audio.sampleRate
                    let nothing: @Sendable () -> Void = {}
                    try await output.play(audio, started: began ? nothing : draw)
                    timeline?.mark(.firstAudio)
                    guard !began else { continue }
                    began = true
                    let first = answer.withLock { answer in
                        answer.sentences += 1
                        guard answer.firstAudio == nil else { return false }
                        answer.firstAudio = start.duration(to: .now)
                        return true
                    }
                    if first { events(.speaking) }
                }
            } catch {
                continue
            }
        }
        if !Task.isCancelled { await output.drain() }
        // Every mark whose sentence started is drawn or dropped before the fade, so none
        // appears after it and the counts are right. The last sentence's marks may land
        // just after its voice ends: finding takes well under a millisecond once the text
        // is read, and that happens while the brain thinks.
        await playing.waitForDraws()
        playing.end()
        answer.withLock { [heard = playing.heard] in
            $0.boardPieces += playing.pieces
            $0.heard = heard
        }
        for (index, task, count) in pending {
            _ = await task.value
            let drawn = playing.drawn(index)
            answer.withLock { answer in
                answer.marks += drawn
                answer.droppedMarks += count - drawn
            }
        }
        if !Task.isCancelled, let drawing { await drawing.finish() }
        if !Task.isCancelled, let board { await board.finish() }
        if !Task.isCancelled { pages.yield(.finish) }
        pages.finish()
    }

    /// What to call when sentence `index` starts playing: put its pieces on the board, and
    /// draw its marks once found, as long as it's still the sentence playing and the turn
    /// wasn't stopped.
    private func draw(
        _ said: Said, sentence index: Int, playing: Playing, pages: PageFeed, unless over: Stopped
    ) -> @Sendable () -> Void {
        let marks = said.marks
        let step = said.step
        let board = board
        if let light = said.light {
            return {
                playing.started(index)
                guard !over.isSet, !playing.isOver else { return }
                pages.yield(.light(light))
            }
        }
        if let step, let board {
            return {
                playing.started(index)
                playing.add(
                    Task { @MainActor in
                        guard !over.isSet, !playing.isOver else { return }
                        board.show(step)
                        playing.addPieces(step.pieces.count)
                    })
            }
        }
        guard let drawing else { return { playing.started(index) } }
        let log = log
        return {
            playing.started(index)
            guard let marks else { return }
            playing.add(
                Task { @MainActor in
                    let found = await marks.value
                    guard !over.isSet, !found.isEmpty, playing.claim(index, count: found.count) else { return }
                    drawing.show(found)
                    log?.shown(index)
                })
        }
    }
}
