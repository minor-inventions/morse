import Foundation
import Synchronization

/// Typed text, read back from the field it went to before Morse's next step: keys that went
/// somewhere else (another field, a page's shortcuts) stop the run there, and the planner
/// looks again, instead of the next step (a Return, a Send) acting on what it thinks it typed.
///
/// Typing is checked once, plain or into a field by number when it went in as keys: text with a
/// line break or tab already acted on its own, a field set whole by number checks itself, and a
/// field Accessibility can't read (or a password field, never read) is taken at its word.
final class ReadBack: Sendable {
    private let typed = Mutex<(pid: Int32, text: String)?>(nil)

    /// After `command` ran in the app with `pid`, with `effect` what the executor said it did.
    func ran(_ command: AgentCommand, pid: Int32?, effect: String) {
        typed.withLock { typed in
            switch command {
            case .type(let text) where Self.plainly(text):
                typed = pid.map { ($0, text) }
            // `MacExecutor` types into an empty field by number as keys, after focusing it.
            case .typeInto(_, let text) where Self.plainly(text) && effect.hasPrefix("typed "):
                typed = pid.map { ($0, text) }
            case .wait, .say, .show, .ask, .volume: break
            default: typed = nil
            }
        }
    }

    /// Before a step that acts: a refusal when the text typed last isn't in the field that has
    /// focus. A field still catching up gets one more read, 150 ms later.
    func check(before command: AgentCommand, reading targets: any TargetReader) async throws {
        guard command.acts, let (pid, text) = take() else { return }
        for attempt in 0..<2 {
            guard let value = await targets.text(pid: pid), !Self.holds(value, text) else { return }
            if attempt == 0 { try await Task.sleep(for: .milliseconds(150)) }  // timing-ok: a field catching up
        }
        throw StepRefusal("the text Morse typed isn't in the field that has focus, so it stopped there")
    }

    /// Text with no line break or tab, which act on their own.
    static func plainly(_ text: String) -> Bool {
        !text.contains(where: { $0.isNewline || $0 == "\t" })
    }

    /// The typing still to check, taken so it's checked once.
    private func take() -> (pid: Int32, text: String)? {
        typed.withLock { typed in
            defer { typed = nil }
            return typed
        }
    }

    /// Whether `value` holds `text`, with case, runs of spaces and curly quotes set aside:
    /// fields capitalize and turn quotes curly, and web pages turn spaces into non-breaking ones.
    static func holds(_ value: String, _ text: String) -> Bool {
        let wanted = plain(text)
        return wanted.isEmpty || plain(value).contains(wanted)
    }

    private static func plain(_ text: String) -> String {
        let straight = text.map { character -> Character in
            switch character {
            case "\u{2018}", "\u{2019}": "'"
            case "\u{201C}", "\u{201D}": "\""
            default: character
            }
        }
        return String(straight).lowercased().split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }
}

/// Only the original handle can answer. Missing evidence is distinct from a readable mismatch.
enum ControlEffect {
    case confirmed, contradicted, unknown

    static func verify(_ number: Int, matches: () async throws -> Bool?) async throws {
        var outcome = ControlEffect.unknown
        for attempt in 0..<2 {
            try Task.checkCancellation()
            do {
                switch try await matches() {
                case true?: outcome = .confirmed
                case false?: outcome = .contradicted
                case nil: outcome = .unknown
                }
            } catch is StepRefusal {
                outcome = .unknown
            }
            try Task.checkCancellation()
            if outcome == .confirmed { return }
            if attempt == 0 {
                try await Task.sleep(for: .milliseconds(150))  // timing-ok: delayed control update
            }
        }
        let why = outcome == .unknown ? "couldn't read the result" : "the value didn't match"
        throw StepRefusal("#\(number) \(why). Check the control before continuing.", inputPosted: true)
    }
}
