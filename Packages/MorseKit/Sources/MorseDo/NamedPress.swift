import Foundation
import MorseContext

/// "Click Reply": a control asked for by its own name, which needs no planner. Only a request
/// that is nothing but a press word and the whole name of exactly one control on screen counts.
/// Anything else (two that fit, a description, a second step) is left to the planner.
enum NamedPress {
    static let verbs: Set<String> = ["click", "press", "tap", "hit"]
    /// A field takes focus or text, not a press.
    static let pressable: Set<String> = [
        "button", "link", "tab", "checkbox", "radio button", "switch", "pop-up button", "menu button", "menu item",
        "disclosure triangle",
    ]
    /// What people call a control after its name: "the Reply button".
    static let kinds: [String: Set<String>] = [
        "button": ["button", "pop-up button", "menu button", "radio button"], "link": ["link"],
        "tab": ["tab", "radio button"], "checkbox": ["checkbox"], "switch": ["switch", "checkbox"],
        "menu": ["pop-up button", "menu button"],
    ]

    static func control(_ request: String, on sight: Sight) -> AppControl? {
        // One that wasn't read could have the same name; one behind another app isn't what the user sees.
        guard sight.readEveryControl, sight.front == nil, var name = name(request) else { return nil }
        var found = named(name.words, on: sight)
        if name.words.count > 1, let kind = name.words.last.flatMap({ kinds[$0] }) {
            name.words.removeLast()
            found += named(name.words, on: sight).filter { kind.contains($0.role) }
        } else if name.verb != "click", name.words.count == 1, isKey(name.words[0]) {
            // "Press delete" is the key; "press the delete button" isn't.
            return nil
        }
        // Chrome can list one button twice, through its row and its column.
        var distinct: [AppControl] = []
        for control in found where !distinct.contains(where: { $0.frame == control.frame && $0.role == control.role }) {
            distinct.append(control)
        }
        guard distinct.count == 1, let control = distinct.first, pressable.contains(control.role), !control.secure,
            sight.shows(control), sight.handles?.isEnabled(control.number) != false
        else { return nil }
        return control
    }

    /// The press word and the name after it, or nil when the request isn't one.
    private static func name(_ request: String) -> (verb: String, words: [String])? {
        var words = words(request)
        if words.first == "please" { words.removeFirst() }
        if words.count > 2, ["can", "could"].contains(words[0]), words[1] == "you" { words.removeFirst(2) }
        if words.last == "please" { words.removeLast() }
        guard let verb = words.first, verbs.contains(verb) else { return nil }
        words.removeFirst()
        if words.count > 1, words[0] == "on" { words.removeFirst() }
        if words.count > 1, words[0] == "the" { words.removeFirst() }
        return words.isEmpty ? nil : (verb, words)
    }

    private static func named(_ name: [String], on sight: Sight) -> [AppControl] {
        sight.controls.filter { control in
            guard let label = control.label else { return false }
            // A title and a description are read as "Reply — Reply to the sender": the title names it.
            return words(label) == name || label.range(of: " — ").map { words(String(label[..<$0.lowerBound])) } == name
        }
    }

    private static func isKey(_ word: String) -> Bool {
        KeyCodes.codes[word] != nil || KeyCodes.aliases[word] != nil
    }

    /// Lowercased words. A plus counts as one, so "New" isn't the whole name of "+ New".
    private static func words(_ text: String) -> [String] {
        text.lowercased().replacingOccurrences(of: "+", with: " plus ")
            .split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }
}

extension Sight {
    /// Whether the user can see `control`: its middle is on the display, and in the window when known.
    fileprivate func shows(_ control: AppControl) -> Bool {
        let middle = CGPoint(x: control.frame.midX, y: control.frame.midY)
        if let windowFrame, !windowFrame.contains(middle) { return false }
        return geometry?.display.contains(middle) != false
    }
}

extension AgentRun.State {
    enum Pressed {
        /// Pressed, and nothing more was asked.
        case done(AgentRun.Ending)
        /// Refused, or the user added something: the planner carries on from a new look.
        case lookAgain(Sight?)
        /// Not a control asked for by name.
        case plan
    }

    /// Presses the control `request` names, behind the same gate as a planner's step.
    mutating func pressNamed(_ request: String, on sight: Sight) async throws -> Pressed {
        let replies = RunReplies.current
        guard replies?.pending != true, let control = NamedPress.control(request, on: sight) else { return .plan }
        var tally = ReplyTally()
        let line = PlannedLine.command(.pressControl(control.number), line: "press #\(control.number)")
        let outcome = try await handle(line, on: sight, tally: &tally)
        guard outcome == .next, replies?.finishIfEmpty() != false else {
            return .lookAgain(tally.settleTarget(sight))
        }
        return .done(.done("Pressed “\(control.label ?? request)”."))
    }
}
