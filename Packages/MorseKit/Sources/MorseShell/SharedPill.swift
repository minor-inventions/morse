import MorseCore
import MorseDo

/// While composing, the transcript shows assistant progress and the pill shows the
/// message field. Outside the card the assistant and dictation share one pill.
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

    /// Spoken requests have their own listening state. In an open card, dictation
    /// writes into the composer even while the assistant works.
    public static func shown(dictation: Pill, session: Session, chatOpen: Bool = false) -> Pill {
        if !chatOpen { return assist(session).map(Pill.assistant) ?? dictation }
        if case .listening(let heard) = session.phase { return .assistant(.listening(heard)) }
        switch dictation {
        case .listening, .handsFree: return .chat(.listening)
        case .working, .cleaning: return .chat(.working)
        case .problem, .download:
            // Keep Cancel clickable until the countdown ends.
            if case .confirming = session.phase { return .chat(.ready) }
            return dictation
        case .idle, .locked, .hint, .chat, .assistant: return .chat(.ready)
        }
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
            let working = "Working on it…"
            if session.escapeArmed { return .working(stopping) }
            // Words said before any step: they show while Morse still works.
            guard let said = session.said, !said.isEmpty else { return .working(working) }
            return .saying(step: working, words: said, speaking: session.speaking)
        case .acting(let step):
            if session.escapeArmed { return .working(stopping) }
            guard let said = session.said, !said.isEmpty else { return .working(step) }
            return .saying(step: step, words: said, speaking: session.speaking)
        case .confirming(let countdown):
            return .confirming(target: countdown.target, remaining: countdown.remaining, action: countdown.action)
        case .finished(let summary):
            // A request answered with `say` and a bare `done` ends on what was said.
            return .ended(.done, summary ?? session.said ?? "Done", speaking: session.speaking)
        case .failed(let why):
            return .ended(.failed, why, speaking: session.speaking)
        case .stopped(let why):
            return .ended(.stopped, why, speaking: false)
        }
    }
}
