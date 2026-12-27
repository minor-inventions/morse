import Foundation
import MorseContext

extension SafetyGate {
    static func normalized(_ label: String) -> String {
        label.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
    }

    static func sends(_ label: String) -> Bool {
        let words = normalized(label).split(whereSeparator: { !$0.isLetter })
        return words.contains("send") || words.contains("resend") || words.first == "post"
            || (["deliver", "submit"].contains(words.first ?? "")
                && words.contains { ["message", "reply", "email", "mail"].contains($0) })
    }

    /// A numbered, multiline message body may be set as a value, never typed as key events.
    static func valueOnly(_ control: AppControl, text: String) -> Bool {
        control.role == "text area" && text.contains(where: \.isNewline)
            && text.last?.isNewline == false && !text.contains("\t")
    }

    /// Treat Return as delivery outside known navigation, even when the decision model would clear it.
    /// Combined edits and keystrokes, menu sends and ambiguous targets have no verifiable single press.
    static func delivery(_ command: AgentCommand, reach: Reach, on sight: Sight) -> Bool {
        let facts = reach.facts
        let label = normalized(facts.label)
        let app = facts.app.lowercased()
        let editor = ["notes", "textedit", "pages", "numbers", "keynote", "xcode"].contains(app)
        let browser = [
            "safari", "google chrome", "chrome", "firefox", "arc", "microsoft edge", "brave browser", "orion", "zen",
        ].contains(app)
        let messaging =
            ["mail", "messages", "slack", "whatsapp", "telegram", "discord", "outlook", "teams"]
            .contains(facts.app.lowercased())
            || [facts.window, sight.window ?? "", label].contains {
                $0.lowercased().split(whereSeparator: { !$0.isLetter }).contains {
                    [
                        "compose", "mail", "gmail", "message", "messages", "chat", "reply", "draft", "whatsapp",
                        "slack", "telegram", "discord", "teams", "outlook",
                    ].contains($0)
                }
            }
            || sight.controls.contains { sends($0.label ?? "") }
        let possibleComposer = messaging || (browser && sight.partial)
        if sends(facts.label) || sends(reach.name) { return true }
        if possibleComposer && ["submit", "deliver"].contains(label.split(separator: " ").first ?? "") { return true }
        let input = textRoles.contains(facts.role)
        let unknownControl = possibleComposer && label.isEmpty && !input
        let uncertain =
            unknownControl
            || !editor
                && (facts.role.isEmpty || facts.role == "AXTextArea"
                    || (browser && input && !label.contains("address")))
        switch command {
        case .press(let chord):
            if ["cmd+shift+d", "ctrl+return", "cmd+return"].contains(chord.written) { return true }
            if chord.key == "return" {
                return !(editor && input) && (messaging || uncertain)
            }
            return chord.key == "space" && unknownControl
        case .type(let text), .typeInto(_, let text):
            switch reach.action {
            case .type(let keys), .typeInto(let keys), .replace(let keys):
                if keys == .tabReturn || keys == .tabSpace { return true }
                if keys == .returnKey { return !(editor && input) && (messaging || uncertain) }
            default: break
            }
            return unknownControl && text.contains(" ")
        case .pressControl, .click, .double, .choose, .drag:
            return !reach.judged && possibleComposer
        default: return false
        }
    }
}
