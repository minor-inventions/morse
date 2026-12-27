import Foundation
import MorseContext

extension SafetyGate {
    static func sends(_ label: String) -> Bool {
        let words = label.lowercased().split(whereSeparator: { !$0.isLetter })
        return words.contains("send") || words.contains("resend") || words.first == "post"
    }

    /// Treat Return as delivery outside known navigation, even when the decision model would clear it.
    /// Combined edits and keystrokes, menu sends and ambiguous targets have no verifiable single press.
    static func delivery(_ command: AgentCommand, reach: Reach, on sight: Sight) -> Bool {
        let facts = reach.facts
        let label = facts.label.lowercased()
        let messaging =
            ["mail", "messages", "slack", "whatsapp", "telegram", "discord", "outlook", "teams"]
            .contains(facts.app.lowercased())
            || [facts.window, label].contains {
                $0.lowercased().split(whereSeparator: { !$0.isLetter }).contains {
                    ["compose", "mail", "gmail", "message", "messages", "chat", "reply", "draft"].contains($0)
                }
            }
            || sight.controls.contains { sends($0.label ?? "") }
        if sends(facts.label) || sends(reach.name) { return true }
        switch command {
        case .press(let chord):
            if ["cmd+shift+d", "ctrl+return", "cmd+return"].contains(chord.written) { return true }
            if chord.key == "return" {
                return messaging || facts.role.isEmpty || facts.role == "AXTextArea"
            }
            return chord.key == "space" && messaging && label.isEmpty && !textRoles.contains(facts.role)
        case .type(let text), .typeInto(_, let text):
            return tabsAway(text)
                || (text.contains(where: \.isNewline)
                    && (messaging || facts.role.isEmpty || facts.role == "AXTextArea"))
                || (messaging && label.isEmpty && !textRoles.contains(facts.role) && text.contains(" "))
        case .pressControl, .click, .double, .choose, .drag:
            return !reach.judged && messaging || (messaging && ["submit", "deliver"].contains(label))
        default: return false
        }
    }
}
