import Foundation
import MorseCore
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
/// (docs/adr/0028-morse-draws-on-the-screen-in-a-click-through-ove.md).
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

    public init(
        assistant: any Assistant, voice: any TextToSpeech, output: any AudioOutput, provider: String,
        drawing: (any Drawing)? = nil
    ) {
        self.assistant = assistant
        self.voice = voice
        self.output = output
        self.provider = provider
        self.drawing = drawing
    }

    /// Moments the app shows: the pill goes from looking to answering at `.speaking`.
    public enum Event: Sendable, Equatable {
        /// The model's first words arrived.
        case firstText
        /// The first sentence started playing.
        case speaking
    }

    /// How it went. `text` is the whole answer as spoken, without marks (for history), never logged.
    public struct Answer: Sendable, Equatable {
        public var text = ""
        /// From `start` to the model's first words, and to the first sentence queued to play.
        public var firstText: Duration?
        public var firstAudio: Duration?
        public var sentences = 0
        /// Marks sent to be drawn, and marks dropped: malformed, or pointing at nothing
        /// Morse showed. Counts only, for the logs.
        public var marks = 0
        public var droppedMarks = 0
        /// The model failed; what's in `text` was still spoken, then the error.
        public var error: AssistantError?
        /// Stopped by the user before the end.
        public var stopped = false

        public init() {}
    }

    /// Asks, speaks, and returns when the last sentence has played or the turn was
    /// stopped. `start`: when the question ended (key release), for the timings.
    public func run(
        _ question: Question, from start: ContinuousClock.Instant = .now,
        events: @escaping @Sendable (Event) -> Void = { _ in }
    ) async -> Answer {
        let answer = Mutex(Answer())
        let (sentences, feed) = AsyncStream<MarkedSentences.Sentence>.makeStream()
        let output = output
        let drawing = drawing
        let over = Stopped()
        let placement = question.screen.map(Placement.init)
        await withTaskCancellationHandler {
            async let spoken: Void = speak(
                sentences, placement: placement, over: over, start: start, answer: answer, events: events)
            await think(question, into: feed, start: start, answer: answer, events: events)
            feed.finish()
            await spoken
        } onCancel: {
            over.set()
            feed.finish()
            Task { await output.stop() }
            if let drawing { Task { @MainActor in drawing.clear() } }
        }
        return answer.withLock { answer in
            if Task.isCancelled { answer.stopped = true }
            return answer
        }
    }

    /// The model's answer, cut into sentences for `speak`.
    private func think(
        _ question: Question, into feed: AsyncStream<MarkedSentences.Sentence>.Continuation,
        start: ContinuousClock.Instant, answer: borrowing Mutex<Answer>, events: @Sendable (Event) -> Void
    ) async {
        var cutter = MarkedSentences()
        func send(_ sentences: [MarkedSentences.Sentence]) {
            for sentence in sentences {
                answer.withLock { answer in
                    guard !sentence.text.isEmpty else { return }
                    answer.text += answer.text.isEmpty ? sentence.text : " " + sentence.text
                }
                feed.yield(sentence)
            }
        }
        defer { answer.withLock { $0.droppedMarks += cutter.dropped } }
        do {
            for try await piece in assistant.answer(question) {
                let first = answer.withLock { answer in
                    guard answer.firstText == nil, !piece.isEmpty else { return false }
                    answer.firstText = start.duration(to: .now)
                    return true
                }
                if first { events(.firstText) }
                send(cutter.add(piece))
            }
            send(cutter.finish())
        } catch {
            guard !Task.isCancelled, !(error is CancellationError) else { return }
            send(cutter.finish())
            let failure = error as? AssistantError ?? .cutOff
            answer.withLock { $0.error = failure }
            feed.yield(MarkedSentences.Sentence(failure.spoken(provider: provider)))
        }
    }

    /// Speaks each sentence as it comes, synthesizing the next while one plays, and draws
    /// its marks as it starts.
    private func speak(
        _ sentences: AsyncStream<MarkedSentences.Sentence>, placement: Placement?, over: Stopped,
        start: ContinuousClock.Instant, answer: borrowing Mutex<Answer>, events: @Sendable (Event) -> Void
    ) async {
        // The voice's sample rate, once it has spoken.
        var rate: Double?
        for await sentence in sentences {
            guard !Task.isCancelled else { break }
            // Checked against what Morse saw: a mark that points at nothing is dropped here.
            let marks = drawing == nil ? [] : sentence.marks.compactMap { placement?.place($0) }
            answer.withLock { answer in
                answer.marks += marks.count
                answer.droppedMarks += sentence.marks.count - marks.count
            }
            let draw = draw(marks, unless: over)
            let said = Speakable.text(sentence.text)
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
        if !Task.isCancelled, let drawing { await drawing.finish() }
    }

    /// What to call when a sentence starts playing: draw its marks, unless the turn was
    /// stopped in the meantime.
    private func draw(_ marks: [Placement.Result], unless over: Stopped) -> @Sendable () -> Void {
        guard let drawing, !marks.isEmpty else { return {} }
        return {
            Task { @MainActor in
                guard !over.isSet else { return }
                drawing.show(marks)
            }
        }
    }
}

/// Set once the turn is stopped, so a mark already on its way is never drawn after.
private final class Stopped: Sendable {
    private let flag = Mutex(false)
    var isSet: Bool { flag.withLock { $0 } }
    func set() { flag.withLock { $0 = true } }
}
