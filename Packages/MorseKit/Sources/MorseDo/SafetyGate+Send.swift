import Foundation
import MorseContext

extension SafetyGate {
    static func sends(_ label: String) -> Bool {
        let words = label.lowercased().split(whereSeparator: { !$0.isLetter })
        return words.contains("send") || words.contains("resend") || words.first == "post"
            || (["deliver", "submit"].contains(words.first ?? "")
                && words.contains { ["message", "reply", "email", "mail"].contains($0) })
    }

    /// Treat Return as delivery outside known navigation, even when the decision model would clear it.
    /// Combined edits and keystrokes, menu sends and ambiguous targets have no verifiable single press.
    static func delivery(_ command: AgentCommand, reach: Reach, on sight: Sight) -> Bool {
        let facts = reach.facts
        let label = facts.label.lowercased()
        let messaging =
            ["mail", "messages", "slack", "whatsapp", "telegram", "discord", "outlook", "teams"]
            .contains(facts.app.lowercased())
            || [facts.window, sight.window ?? "", label].contains {
                $0.lowercased().split(whereSeparator: { !$0.isLetter }).contains {
                    ["compose", "mail", "gmail", "message", "messages", "chat", "reply", "draft"].contains($0)
                }
            }
            || sight.controls.contains { sends($0.label ?? "") }
        if sends(facts.label) || sends(reach.name) { return true }
        let editor = ["notes", "textedit", "pages", "numbers", "keynote", "xcode"].contains(facts.app.lowercased())
        let uncertain = !editor && (facts.role.isEmpty || facts.role == "AXTextArea")
        switch command {
        case .press(let chord):
            if ["cmd+shift+d", "ctrl+return", "cmd+return"].contains(chord.written) { return true }
            if chord.key == "return" {
                return messaging || uncertain
            }
            return chord.key == "space" && messaging && label.isEmpty && !textRoles.contains(facts.role)
        case .type(let text), .typeInto(_, let text):
            switch reach.action {
            case .type(let keys), .typeInto(let keys), .replace(let keys):
                if keys == .tabReturn || keys == .tabSpace { return true }
                if keys == .returnKey { return messaging || uncertain }
            default: break
            }
            return messaging && label.isEmpty && !textRoles.contains(facts.role) && text.contains(" ")
        case .pressControl, .click, .double, .choose, .drag:
            return !reach.judged && messaging
                || (messaging && ["submit", "deliver"].contains(label.split(separator: " ").first ?? ""))
        default: return false
        }
    }
}
