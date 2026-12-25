import Foundation
import MorseContext
import MorseSafety

/// What a question may do. A task's gate asks "could this send, delete or pay?"; nobody who asked a
/// question wanted anything changed at all, so this asks "is it more than getting about?".
extension SafetyGate {
    func changes(_ command: AgentCommand, on observation: Sight) async -> Bool {
        switch command {
        case .click(let pixel, _, _), .double(let pixel):
            guard let point = observation.geometry?.point(pixel) else { return false }
            let hit = await targets.hit(at: point)
            if Self.editable(hit) { return false }
            return hit.map { Self.changes(role: $0.role, label: Self.label($0) ?? "") } ?? false
        case .pressControl(let number):
            guard let control = observation.control(number) else { return false }
            return control.secure
                || Self.changes(role: AppControls.role(named: control.role), label: control.label ?? "")
        case .typeInto(let number, let text):
            guard let control = observation.control(number) else { return false }
            let role = AppControls.role(named: control.role), label = control.label ?? ""
            return !Self.takes(text, role: role, label: label, empty: (control.value ?? "").isEmpty)
        case .type(let text):
            guard let pid = observation.pid, let focus = await targets.focus(pid: pid) else { return true }
            let held = await targets.text(pid: pid)
            return !Self.takes(text, role: focus.role, label: focus.label, empty: held?.isEmpty == true)
        case .press(let chord):
            var focus: ScreenReader.Hit?
            if let pid = observation.pid { focus = await targets.focus(pid: pid) }
            if Self.getsAbout(chord) {
                // On a slider or an open choice, an arrow sets another value.
                return Self.steps.contains(chord.key) && Self.stepped.contains(focus?.role ?? "")
            }
            guard chord.modifiers.isEmpty, chord.key == "return", let focus else { return true }
            return !Self.finds(focus.role, focus.label)
        case .drag, .calendar(.add), .calendar(.move), .open(.gmail(.draft)), .open(.mail): return true
        case .open(.web(let url)): return GmailLink.drafts(url)
        case .move, .scroll, .focus, .open, .wait, .say, .show, .ask, .done, .calendar: return false
        }
    }

    /// What to count down before ticking a named box or option: it may only filter what's shown ("Under
    /// $20"), or it may be a setting, and its name doesn't say which. Nor does a long name that starts with a
    /// word like "Book" or "Report".
    func unsure(_ command: AgentCommand, on observation: Sight) async -> Confirmation? {
        let role: String, label: String?, place: CGRect
        switch command {
        case .click(let pixel, _, _), .double(let pixel):
            guard let point = observation.geometry?.point(pixel), let hit = await targets.hit(at: point) else {
                return nil
            }
            (role, label, place) = (hit.role, Self.label(hit), Self.spot(point))
        case .pressControl(let number):
            guard let control = observation.control(number) else { return nil }
            (role, label, place) = (AppControls.role(named: control.role), control.label, control.frame)
        default: return nil
        }
        // One with no name counts down already, as in a task.
        guard let label, !label.isEmpty,
            ["AXCheckBox", "AXRadioButton"].contains(role)
                || Self.commands.contains(role) && Self.words(label).first.map(Self.verbs.contains) == true
        else { return nil }
        return Confirmation(target: label, source: "rules", place: place, app: observation.app ?? "")
    }

    /// Setting what holds a state, or a control named for a change. A link's or tab's name is mostly
    /// about what it opens ("Your order has shipped"): only one that is itself the change counts.
    static func changes(role: String, label: String) -> Bool {
        if ["AXSwitch", "AXSlider", "AXIncrementor"].contains(role) { return true }
        let words = words(label)
        guard let first = words.first else { return false }
        if verbs.contains(first), words.count <= 3 { return true }
        guard commands.contains(role) else { return false }
        // "Save changes to profile" is one however long; "Orders" only names a place, and a task's rules
        // still count down on it.
        return plain.contains(first) || ConsequentialLabel.matches(label) && !verbs.isDisjoint(with: words)
    }

    private static func words(_ label: String) -> [Substring] {
        label.lowercased().split(whereSeparator: { !$0.isLetter })
    }

    private static let commands: Set<String> = ["AXButton", "AXMenuItem"]
    /// What an arrow key sets when it has focus, and those keys.
    private static let stepped: Set<String> = [
        "AXSlider", "AXIncrementor", "AXRadioButton", "AXPopUpButton", "AXComboBox", "AXSwitch",
    ]
    private static let steps: Set<String> = ["left", "right", "up", "down", "home", "end", "pageup", "pagedown"]

    /// Typing changes nothing in a field that searches, or in an empty one-line field. Anywhere else it
    /// adds to or replaces what the user wrote.
    private static func takes(_ text: String, role: String, label: String, empty: Bool) -> Bool {
        // A tab moves on, and the rest lands in a field nobody checked.
        if text.contains("\t") { return false }
        if finds(role, label) { return true }
        return textRoles.contains(role) && role != "AXTextArea" && empty && !text.contains(where: \.isNewline)
    }

    private static func finds(_ role: String, _ label: String) -> Bool {
        if searches(role, label) { return true }
        guard textRoles.contains(role), role != "AXTextArea" else { return false }
        let words = label.lowercased().split(whereSeparator: { !$0.isLetter })
        return words.first == "find" || words.first == "filter"
    }

    /// Keys that only move around: the everyday shortcuts without cut, paste, undo, close and new.
    private static func getsAbout(_ chord: KeyChord) -> Bool {
        if chord.modifiers.isEmpty { return chord.key.count > 1 && !commits(chord) }
        return everyday.subtracting(["cmd+x", "cmd+v", "cmd+z", "cmd+shift+z", "cmd+w", "cmd+n"])
            .contains(chord.written)
    }

    /// The verbs that are nothing else, so a button starting with one does it.
    private static let plain: Set<Substring> = [
        "accept", "allow", "apply", "approve", "archive", "buy", "confirm", "create", "decline", "delete", "disable",
        "discard", "enable", "erase", "install", "publish", "purchase", "reject", "remove", "rename", "revoke", "save",
        "send", "submit", "subscribe", "unfollow", "uninstall", "unsubscribe", "upload",
    ]
    private static let verbs: Set<Substring> = [
        "accept", "add", "allow", "apply", "approve", "archive", "block", "book", "buy", "clear", "confirm",
        "create", "decline", "delete", "disable", "discard", "enable", "erase", "follow", "grant", "install", "join",
        "leave", "like", "log", "mark", "move", "mute", "pay", "pin", "place", "publish", "purchase", "reject",
        "remove", "rename", "report", "reserve", "reset", "revoke", "save", "send", "sign", "snooze", "star",
        "submit", "subscribe", "transfer", "trash", "turn", "undo", "unfollow", "uninstall", "unlike", "unmute",
        "unpin", "unstar", "unsubscribe", "update", "upload",
    ]
}
