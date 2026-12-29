import ApplicationServices
import Foundation
import MorseContext

/// What a question may do. It gets about as a task does, opening, scrolling, searching and filtering to
/// find the answer, but nobody asked for a change, so a step that would make one is refused: neither a
/// model's slip nor text on a page can cause it. What a name leaves open waits on the countdown.
extension SafetyGate {
    static let refusal = GateVerdict.refuse(
        "that could change, send or delete something, and this is a question: find the answer another way")

    /// `.go` leaves the step to a task's own rules.
    func question(_ command: AgentCommand, on observation: Sight) async -> GateVerdict {
        switch command {
        case .click, .double:
            guard let reach = await reach(command, on: observation), let place = reach.place else { return .go }
            if Self.delivery(command, reach: reach, on: observation) { return Self.refusal }
            return Self.pressing(reach.facts.role, reach.judged ? reach.name : "", at: place, observation)
        case .pressControl(let number):
            guard let control = observation.control(number) else { return .go }
            if control.secure { return Self.refusal }
            let role = AppControls.role(named: control.role)
            return Self.pressing(role, control.label ?? "", at: control.frame, observation)
        case .choose(let number, let option):
            // It may filter or sort, or be a setting: one that's on or off only ever is.
            guard let control = observation.control(number) else { return .go }
            let opener = Self.naming(role: AppControls.role(named: control.role), label: control.label ?? "")
            let picked = Self.naming(role: kAXMenuItemRole, label: option)
            guard !Self.sends(option), !Self.sends(control.label ?? ""),
                AccessibilityControls.opensMenu(control), opener != .change, picked != .change,
                !Self.states.contains(option.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
            else {
                return Self.refusal
            }
            return .confirm(
                .init(target: option, source: "rules", place: control.frame, app: observation.app ?? ""))
        case .typeInto(let number, let text):
            guard let control = observation.control(number) else { return .go }
            let role = AppControls.role(named: control.role), empty = (control.value ?? "").isEmpty
            return Self.takes(text, role: role, label: control.label ?? "", empty: empty) ? .go : Self.refusal
        case .type(let text):
            guard let pid = observation.pid, let focus = await targets.focus(pid: pid) else { return Self.refusal }
            let empty = await targets.text(pid: pid)?.isEmpty == true
            return Self.takes(text, role: focus.role, label: focus.label, empty: empty) ? .go : Self.refusal
        case .press(let chord):
            var focus: ScreenReader.Hit?
            if let pid = observation.pid { focus = await targets.focus(pid: pid) }
            // Back, forward and the next field: in what someone writes, an editor's indent.
            if Self.indents.contains(chord.written) {
                guard let focus else { return Self.refusal }
                let writes = chord.key == "tab" ? focus.role == "AXTextArea" : Self.editable(focus)
                return writes ? Self.refusal : .go
            }
            if Self.around.contains(chord.written) {
                // On a slider or an open choice, an arrow sets another value.
                return Self.steps.contains(chord.key) && Self.stepped.contains(focus?.role ?? "") ? Self.refusal : .go
            }
            guard chord.modifiers.isEmpty, chord.key == "return", let focus else { return Self.refusal }
            return Self.finds(focus.role, focus.label) ? .go : Self.refusal
        case .drag, .volume, .calendar(.add), .calendar(.move), .open(.gmail(.draft)), .open(.mail): return Self.refusal
        case .open(.web(let url)): return GmailLink.drafts(url) ? Self.refusal : .go
        case .move, .scroll, .focus, .open, .wait, .say, .show, .ask, .done, .calendar: return .go
        }
    }

    enum Naming { case change, unclear, place }

    private static func pressing(_ role: String, _ label: String, at place: CGRect, _ observation: Sight)
        -> GateVerdict
    {
        if sends(label) { return refusal }
        return switch naming(role: role, label: label) {
        case .change: refusal
        case .unclear: .confirm(.init(target: label, source: "rules", place: place, app: observation.app ?? ""))
        case .place: .go
        }
    }

    /// Whether a name says that pressing it changes something. A button's name is what it does ("Save changes
    /// to profile"), a link's is mostly where it goes ("Purchase history"), and "Under $20" may be a filter
    /// or a setting. One with no name is left to a task's rules, which count down.
    static func naming(role: String, label: String) -> Naming {
        if ["AXSwitch", "AXSlider", "AXIncrementor"].contains(role) { return .change }
        // "Don't Save" throws work away: it's judged by the same verb.
        let words = label.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .drop { ["yes", "ok", "please", "don", "t", "do", "not"].contains($0) }.map(String.init)
        guard let first = words.first else { return .place }
        let button = ["AXButton", "AXMenuItem"].contains(role)
        // All of it is the command: "Star", "Add to cart", "Sign out".
        let whole =
            words.count == 1 || ["to", "as"].contains(words[1]) || words.count == 2 && particles.contains(words[1])
        if always.contains(first), button || whole || words.count == 2 { return .change }
        if usually.contains(first), button ? words.count <= 3 : whole { return .change }
        let ticks = ["AXCheckBox", "AXRadioButton"].contains(role)
        let starts = always.contains(first) || usually.contains(first) || either.contains(first)
        return ticks || starts || first == "cancel" && words.count > 1 ? .unclear : .place
    }

    /// Typing changes nothing in a field that searches, or in an empty one-line field. Anywhere else it
    /// adds to or replaces what the user wrote.
    private static func takes(_ text: String, role: String, label: String, empty: Bool) -> Bool {
        // A tab or a return can move on, and what follows lands in a field nobody checked.
        if text.dropLast(text.last?.isNewline == true ? 1 : 0).contains(where: { $0 == "\t" || $0.isNewline }) {
            return false
        }
        if finds(role, label) { return true }
        return textRoles.contains(role) && role != "AXTextArea" && empty && !text.contains(where: \.isNewline)
    }

    private static func finds(_ role: String, _ label: String) -> Bool {
        if searches(role, label) { return true }
        guard textRoles.contains(role), role != "AXTextArea" else { return false }
        let first = label.lowercased().split(whereSeparator: { !$0.isLetter }).first
        return first == "find" || first == "filter"
    }

    /// Keys that only move around, in any app: reload is a reply in Mail, and a copy replaces what the user
    /// copied.
    private static let around: Set<String> = steps.union([
        "escape", "cmd+l", "cmd+t", "cmd+f", "cmd+a", "cmd+=", "cmd+-", "cmd+0", "cmd+,", "cmd+tab",
        "cmd+shift+t", "cmd+up", "cmd+down", "cmd+left", "cmd+right", "ctrl+tab", "ctrl+shift+tab",
        "cmd+1", "cmd+2", "cmd+3", "cmd+4", "cmd+5", "cmd+6", "cmd+7", "cmd+8", "cmd+9", "option+left", "option+right",
        "shift+left", "shift+right", "shift+up", "shift+down", "cmd+shift+left", "cmd+shift+right",
    ])

    private static let indents: Set<String> = ["tab", "shift+tab", "cmd+[", "cmd+]"]

    /// What an arrow key sets when it has focus, and those keys.
    private static let stepped: Set<String> = [
        "AXSlider", "AXIncrementor", "AXRadioButton", "AXPopUpButton", "AXComboBox", "AXSwitch",
    ]
    private static let steps: Set<String> = ["left", "right", "up", "down", "home", "end", "pageup", "pagedown"]

    /// Verbs that are nothing else.
    private static let always: Set<String> = [
        "accept", "agree", "allow", "approve", "assign", "authorize", "buy", "confirm", "create", "decline", "delete",
        "disable", "discard", "enable",
        "donate", "duplicate", "erase", "install", "merge", "overwrite", "paste", "publish", "quit", "redeem", "reject",
        "remove", "rename", "replace", "restart", "restore", "revoke", "save", "send", "submit", "subscribe", "wipe",
        "turn", "undo", "unfollow", "uninstall", "unlike", "unmute", "unpin", "unstar", "unsubscribe", "upload",
    ]
    /// Verbs that also start names and topics: "Book reviews", "Mark Chen".
    private static let usually: Set<String> = [
        "add", "archive", "block", "book", "copy", "empty", "follow", "grant", "invite", "join", "leave", "like", "log",
        "mark", "move", "mute",
        "pay", "pin", "place", "post", "purchase", "report", "reserve", "shut", "sign", "snooze", "star", "transfer",
        "trash", "update",
    ]
    /// What a setting is set to.
    private static let states: Set<String> = ["on", "off", "enabled", "disabled", "always", "never"]
    /// Filtering, as often as not.
    private static let either: Set<String> = ["apply", "clear", "reset"]
    private static let particles: Set<String> = ["on", "off", "in", "out", "up", "all", "now", "this", "it"]
}
