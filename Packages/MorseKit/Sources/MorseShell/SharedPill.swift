import Foundation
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
            // Keep the countdown’s × clickable until it ends.
            if case .confirming = session.phase { return .chat(.ready) }
            return dictation
        case .idle, .locked, .hint, .chat, .assistant, .copied: return .chat(.ready)
        }
    }

    /// Only the action can be delayed. The button is in SwiftUI coordinates, the pointer in AppKit's.
    public static func countdownDelay(
        inChat: Bool, replacingTyping: Bool, action: CGRect, pointer: CGPoint, panelHeight: CGFloat
    ) -> Duration {
        let overButton = action.contains(CGPoint(x: pointer.x, y: panelHeight - pointer.y))
        return (inChat ? replacingTyping : overButton) ? .milliseconds(350) : .zero
    }

    /// Interpolate only the current second. The session alone advances the countdown.
    @MainActor public static func countdownFill(remaining: Int, elapsed: Double) -> Double {
        let total = AgentSession.countdown
        return (Double(total - remaining) + min(1, max(0, elapsed))) / Double(total)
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
            // Use only what the gate identified, never the planner's caption.
            let target = countdown.target
            let label: String
            switch countdown.action {
            case .named: label = target
            case .press: label = "Press \(target)"
            case .click: label = "Click marked point"
            case .type(.plain): label = "Type keys"
            case .typeInto(.plain): label = "Type into “\(target)”"
            case .replace(.plain): label = "Replace the text in “\(target)”"
            case .type(let keys): label = "Type with \(keys.names)"
            case .typeInto(let keys): label = "Type with \(keys.names) in “\(target)”"
            case .replace(let keys): label = "Replace text (includes \(keys.names)) in “\(target)”"
            }
            let app = countdown.app.isEmpty ? "" : " in \(countdown.app)"
            return .confirming(label: label + app, remaining: countdown.remaining)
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

private extension Confirmation.Keys {
    var names: String {
        switch self {
        case .plain: ""
        case .returnKey: "Return"
        case .tabSpace: "Tab and Space"
        case .tabReturn: "Tab and Return"
        }
    }
}
