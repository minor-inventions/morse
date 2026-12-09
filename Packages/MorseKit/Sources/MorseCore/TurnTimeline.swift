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

    private let marks = Mutex<[Stage: Double]>([:])

    public init() {}

    /// Now, on the clock the marks use.
    public static var now: Double { ProcessInfo.processInfo.systemUptime }

    /// `stage` happened at `time` (default now). Only the first mark of a stage counts.
    public func mark(_ stage: Stage, at time: Double = TurnTimeline.now) {
        marks.withLock { marks in
            if marks[stage] == nil { marks[stage] = time }
        }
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
    /// speech (before it for the wake), in order. "turn: wait 1240 ms | wake -2810, end 520, …".
    /// Names and numbers only.
    public var summary: String {
        let marks = marks.withLock { $0 }
        let zero = marks[.lastSpeech] ?? marks[.wake] ?? 0
        let parts = Stage.allCases.compactMap { stage in
            marks[stage].map { "\(stage.rawValue) \(Int((($0 - zero) * 1000).rounded()))" }
        }
        let wait = self.wait.map { "\($0) ms" } ?? "none"
        return "turn: wait \(wait) | " + parts.joined(separator: ", ")
    }
}
