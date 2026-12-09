import Foundation
import MorseCore
import MorseModels
import MorseVoice
import Synchronization

/// One question, answered out loud: the model's answer streams in, is cut into
/// sentences, and each is spoken as soon as it's whole, while the model writes the next
/// (docs/adr/0023-the-assistant-is-a-chain-of-replaceable-stages-i.md). The glue between
/// Think (`Assistant`) and Speak (`TextToSpeech`, `AudioOutput`); v2's drawing plugs in
/// here, reading marks from the same stream.
///
/// Stopping is cancelling the task running `run`: the request is dropped, nothing more is
/// synthesized, and the output stops at once.
public struct AssistantTurn: Sendable {
    public let assistant: any Assistant
    public let voice: any TextToSpeech
    public let output: any AudioOutput
    /// Who answers, for the spoken error: "OpenAI", "the server on this Mac".
    public let provider: String

    public init(assistant: any Assistant, voice: any TextToSpeech, output: any AudioOutput, provider: String) {
        self.assistant = assistant
        self.voice = voice
        self.output = output
        self.provider = provider
    }

    /// Moments the app shows: the pill goes from looking to answering at `.speaking`.
    public enum Event: Sendable, Equatable {
        /// The model's first words arrived.
        case firstText
        /// The first sentence started playing.
        case speaking
    }

    /// How it went. `text` is the whole answer as written (for history), never logged.
    public struct Answer: Sendable, Equatable {
        public var text = ""
        /// From `start` to the model's first words, and to the first sentence queued to play.
        public var firstText: Duration?
        public var firstAudio: Duration?
        public var sentences = 0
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
        let (sentences, feed) = AsyncStream<String>.makeStream()
        let output = output
        await withTaskCancellationHandler {
            async let spoken: Void = speak(sentences, start: start, answer: answer, events: events)
            await think(question, into: feed, start: start, answer: answer, events: events)
            feed.finish()
            await spoken
        } onCancel: {
            feed.finish()
            Task { await output.stop() }
        }
        return answer.withLock { answer in
            if Task.isCancelled { answer.stopped = true }
            return answer
        }
    }

    /// The model's answer, cut into sentences for `speak`.
    private func think(
        _ question: Question, into feed: AsyncStream<String>.Continuation, start: ContinuousClock.Instant,
        answer: borrowing Mutex<Answer>, events: @Sendable (Event) -> Void
    ) async {
        var cutter = Sentences()
        do {
            for try await piece in assistant.answer(question) {
                let first = answer.withLock { answer in
                    defer { answer.text += piece }
                    guard answer.firstText == nil, !piece.isEmpty else { return false }
                    answer.firstText = start.duration(to: .now)
                    return true
                }
                if first { events(.firstText) }
                for sentence in cutter.add(piece) { feed.yield(sentence) }
            }
            if let rest = cutter.finish() { feed.yield(rest) }
        } catch {
            guard !Task.isCancelled, !(error is CancellationError) else { return }
            if let rest = cutter.finish() { feed.yield(rest) }
            let failure = error as? AssistantError ?? .cutOff
            answer.withLock { $0.error = failure }
            feed.yield(failure.spoken(provider: provider))
        }
    }

    /// Speaks each sentence as it comes, synthesizing the next while one plays.
    private func speak(
        _ sentences: AsyncStream<String>, start: ContinuousClock.Instant, answer: borrowing Mutex<Answer>,
        events: @Sendable (Event) -> Void
    ) async {
        for await sentence in sentences {
            guard !Task.isCancelled else { break }
            let said = Speakable.text(sentence)
            guard !said.isEmpty, let audio = try? await voice.speak(said), !Task.isCancelled else { continue }
            guard (try? await output.play(audio)) != nil else { continue }
            let first = answer.withLock { answer in
                answer.sentences += 1
                guard answer.firstAudio == nil else { return false }
                answer.firstAudio = start.duration(to: .now)
                return true
            }
            if first { events(.speaking) }
        }
        if !Task.isCancelled { await output.drain() }
    }
}
