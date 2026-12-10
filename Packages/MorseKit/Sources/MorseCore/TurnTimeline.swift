import Foundation
import Synchronization

/// One assistant turn, stage by stage, from the wake word (or the key) to the first sound
/// of the answer: one log line of stage names and milliseconds, never any text
/// (docs/adr/0006-latency-trace.md; the stages are ADR 0035's). The number people feel is
/// `lastSpeech` → `firstAudio`: how long the user waits after they stop talking.
///
/// Times are seconds on the system's uptime clock (`ProcessInfo.systemUptime`, the same
/// clock as host time), so audio timestamps and `DictationEnd`'s times fit in directly.
/// The first mark of each stage wins; later ones are ignored.
public final class TurnTimeline: Sendable {
    public enum Stage: String, CaseIterable, Sendable {
        /// The wake word fired, or the assistant key went down.
        case wake
        /// The last loud slice before the end: when the user stopped talking.
        case lastSpeech = "last speech"
        /// Morse decided the turn was over.
        case endDecided = "end"
        /// The transcript was ready.
        case transcribed
        /// `Route` said it's a question.
        case routed
        /// The look at the front window was done.
        case screenRead = "screen"
        /// The question went to the brain.
        case requestSent = "sent"
        /// The brain's first words arrived.
        case firstToken = "first token"
        /// The first piece of the answer to speak was whole.
        case firstSentence = "first sentence"
        /// The first sound was queued to play.
        case firstAudio = "first audio"
    }

    /// What ended the user's turn: where the wait's first part comes from.
    public enum Ending: String, Codable, CaseIterable, Sendable {
        /// Smart Turn heard a finished question, and the words agreed: 0.6 s (ADR 0035).
        case heardFinished = "Smart Turn"
        /// Nothing heard as finished: the 2 s pause.
        case pause = "2 s pause"
        /// A lone "done".
        case done = "\"done\""
        /// The user let go of the key, or tapped it.
        case key
    }

    private struct Notes {
        var ending: Ending?
        var early = false
        var dropped = 0
    }

    private let marks = Mutex<[Stage: Double]>([:])
    private let notes = Mutex(Notes())

    public init() {}

    /// Now, on the clock the marks use.
    public static var now: Double { ProcessInfo.processInfo.systemUptime }

    /// `stage` happened at `time` (default now). Only the first mark of a stage counts.
    public func mark(_ stage: Stage, at time: Double = TurnTimeline.now) {
        marks.withLock { marks in
            if marks[stage] == nil { marks[stage] = time }
        }
    }

    /// The turn ended this way. The first one counts.
    public func ended(by ending: Ending) {
        notes.withLock { notes in
            if notes.ending == nil { notes.ending = ending }
        }
    }

    /// The answer came from a question sent before the end (ADR 0035's speculative start).
    public func sentEarly() { notes.withLock { $0.early = true } }

    /// A question sent early was cancelled: the user talked on.
    public func droppedEarly() { notes.withLock { $0.dropped += 1 } }

    /// What's kept of this turn on the Mac (`TurnLog`): milliseconds after the last speech
    /// (before it for the wake) per stage, how it ended, which brain and voice. No words.
    public func record(brain: String, voice: String, at date: Date = .now) -> TurnRecord {
        let notes = notes.withLock { $0 }
        return TurnRecord(
            date: date, wait: wait, stages: relative(), ending: notes.ending, early: notes.early,
            dropped: notes.dropped, brain: brain, voice: voice)
    }

    /// Each stage that happened, in milliseconds after the last speech (or the wake).
    private func relative() -> [String: Int] {
        let marks = marks.withLock { $0 }
        let zero = marks[.lastSpeech] ?? marks[.wake] ?? 0
        return Dictionary(
            uniqueKeysWithValues: marks.map { ($0.key.rawValue, Int((($0.value - zero) * 1000).rounded())) })
    }

    /// When `stage` happened, if it has.
    public func time(_ stage: Stage) -> Double? { marks.withLock { $0[stage] } }

    /// Milliseconds from `from` to `to`, if both happened.
    public func milliseconds(from: Stage, to: Stage) -> Int? {
        guard let start = time(from), let end = time(to) else { return nil }
        return Int(((end - start) * 1000).rounded())
    }

    /// The wait the user feels: they stopped talking → the answer started.
    public var wait: Int? { milliseconds(from: .lastSpeech, to: .firstAudio) }

    /// One line for the log: each stage that happened, in milliseconds after the last
    /// speech (before it for the wake), in order, and how the turn ended.
    /// "turn: wait 1240 ms, ended by Smart Turn | wake -2810, end 520, …". Names and numbers only.
    public var summary: String {
        let stages = relative()
        let parts = Stage.allCases.compactMap { stage in stages[stage.rawValue].map { "\(stage.rawValue) \($0)" } }
        let wait = self.wait.map { "\($0) ms" } ?? "none"
        let ending = notes.withLock { $0.ending }.map { ", ended by \($0.rawValue)" } ?? ""
        return "turn: wait \(wait)\(ending) | " + parts.joined(separator: ", ")
    }
}
