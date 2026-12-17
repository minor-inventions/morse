import Foundation
import Synchronization

/// Typed text, read back from the field it went to before Morse's next step: keys that went
/// somewhere else (another field, a page's shortcuts) stop the run there, and the planner
/// looks again, instead of the next step (a Return, a Send) acting on what it thinks it typed.
///
/// Only plain typing is checked, once: text with a line break or tab already acted on its own,
/// a field set by number checks itself, and a field Accessibility can't read (or a password
/// field, never read) is taken at its word.
final class ReadBack: Sendable {
    private let typed = Mutex<(pid: Int32, text: String)?>(nil)

    /// After `command` ran in the app with `pid`.
    func ran(_ command: AgentCommand, pid: Int32?) {
        typed.withLock { typed in
            switch command {
            case .type(let text) where !text.contains(where: { $0.isNewline || $0 == "\t" }):
                typed = pid.map { ($0, text) }
            case .wait, .say: break
            default: typed = nil
            }
        }
    }

    /// Before a step that acts: a refusal when the text typed last isn't in the field that has
    /// focus. A field still catching up gets one more read, 150 ms later.
    func check(before command: AgentCommand, reading targets: any TargetReader) async throws {
        guard command.acts, let (pid, text) = typed.withLock({ typed in defer { typed = nil }; return typed })
        else { return }
        for attempt in 0..<2 {
            guard let value = await targets.text(pid: pid), !Self.holds(value, text) else { return }
            if attempt == 0 { try await Task.sleep(for: .milliseconds(150)) }  // timing-ok: a field catching up
        }
        throw StepRefusal("the text Morse typed isn't in the field that has focus, so it stopped there")
    }

    /// Whether `value` holds `text`, with case and runs of spaces set aside: fields capitalize,
    /// and web pages turn spaces into non-breaking ones.
    static func holds(_ value: String, _ text: String) -> Bool {
        let wanted = plain(text)
        return wanted.isEmpty || plain(value).contains(wanted)
    }

    private static func plain(_ text: String) -> String {
        text.lowercased().split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }
}
