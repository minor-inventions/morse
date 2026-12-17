import MorseCore
import MorseDo

/// Dictation and the assistant share one pill at the bottom of the screen. This decides what
/// it shows: the assistant's session while it shows anything, dictation's state otherwise.
/// They never run at once (each yields to the other), so one always has the pill to itself.
///
/// Pure, so every rule is a test.
public enum SharedPill {
    /// What the session shows, as the session left it.
    public struct Session: Equatable, Sendable {
        public var phase: AgentSession.Phase
        /// The planner's latest words.
        public var said: String?
        /// One Esc came: the next stops.
        public var escapeArmed: Bool
        /// Morse is reading its words aloud.
        public var speaking: Bool

        public init(_ phase: AgentSession.Phase, said: String? = nil, escapeArmed: Bool = false, speaking: Bool = false)
        {
            self.phase = phase
            self.said = said
            self.escapeArmed = escapeArmed
            self.speaking = speaking
        }
    }

    public static func shown(dictation: Pill, session: Session) -> Pill {
        assist(session).map(Pill.assistant) ?? dictation
    }

    /// Nil while the session is idle.
    public static func assist(_ session: Session) -> Pill.Assist? {
        let stopping = "Esc again to stop"
        switch session.phase {
        case .idle:
            return nil
        case .listening(let heard):
            return .listening(heard)
        case .thinking:
            return .working(session.escapeArmed ? stopping : "Working on it…")
        case .acting(let step):
            if session.escapeArmed { return .working(stopping) }
            guard let said = session.said, !said.isEmpty else { return .working(step) }
            return .saying(step: step, words: said, speaking: session.speaking)
        case .confirming(let countdown):
            return .confirming(target: countdown.target, remaining: countdown.remaining)
        case .finished(let summary):
            return .ended(.done, summary ?? "Done", speaking: session.speaking)
        case .failed(let why):
            return .ended(.failed, why, speaking: session.speaking)
        case .stopped(let why):
            return .ended(.stopped, why, speaking: false)
        }
    }
}
