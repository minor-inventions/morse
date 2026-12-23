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
        guard sight.readEveryControl, sight.front == nil, let readings = readings(request) else { return nil }
        // Every reading counts against the others: "click on hold" is "On Hold" or "Hold".
        let found = sight.controls.filter { control in
            readings.contains { isNamed(control, $0.name) || control.value.map(words) == $0.name }
        }
        // Chrome can list one button twice, through its row and its column.
        guard let control = found.first,
            found.allSatisfy({ $0.frame == control.frame && $0.role == control.role && $0.label == control.label }),
            readings.contains(where: { isNamed(control, $0.name) && $0.roles.contains(control.role) }),
            !control.secure, sight.shows(control)
        else { return nil }
        if let handles = sight.handles {
            guard handles.isEnabled(control.number) != false,
                !handles.isNamed(outside: control.frame, { text in readings.contains { $0.name == words(text) } })
            else { return nil }
        }
        return control
    }

    private struct Reading {
        let name: [String]
        var roles = pressable
    }

    /// The names the request could be asking for, or nil when it isn't only a press word and a name.
    private static func readings(_ request: String) -> [Reading]? {
        var words = words(request)
        if words.first == "please" { words.removeFirst() }
        if words.count > 2, ["can", "could"].contains(words[0]), words[1] == "you" { words.removeFirst(2) }
        if words.last == "please" { words.removeLast() }
        guard let verb = words.first, verbs.contains(verb) else { return nil }
        words.removeFirst()
        var names = [words]
        for filler in ["on", "the"] where words.count > 1 && words[0] == filler {
            words.removeFirst()
            names.append(words)
        }
        // "Press delete" is the key; "press the delete button" isn't.
        guard !words.isEmpty, verb == "click" || words.count > 1 || !isKey(words[0]) else { return nil }
        return names.map { Reading(name: $0) }
            + names.compactMap { name in
                guard name.count > 1, let roles = name.last.flatMap({ kinds[$0] }) else { return nil }
                return Reading(name: name.dropLast(), roles: roles)
            }
    }

    private static func isNamed(_ control: AppControl, _ name: [String]) -> Bool {
        control.label.map(words) == name || control.title.map(words) == name
    }

    private static func isKey(_ word: String) -> Bool {
        KeyCodes.codes[word] != nil || KeyCodes.aliases[word] != nil || KeyCodes.modifiers[word] != nil
    }

    /// Lowercased words. Punctuation that isn't said is dropped; any other symbol counts as a
    /// word, so "A" isn't the whole name of "A+", nor "New" of "+ New".
    private static func words(_ text: String) -> [String] {
        let letters = Array(text.lowercased().replacingOccurrences(of: "&", with: " and "))
        var words: [String] = []
        var word = ""
        for (index, letter) in letters.enumerated() {
            if letter.isLetter || letter.isNumber {
                word.append(letter)
                continue
            }
            if !word.isEmpty { words.append(word) }
            word = ""
            let joins =
                letter == "-" && index > 0 && index + 1 < letters.count && !letters[index - 1].isWhitespace
                && !letters[index + 1].isWhitespace
            if !joins, !letter.isWhitespace, !unsaid.contains(letter) { words.append(String(letter)) }
        }
        return word.isEmpty ? words : words + [word]
    }

    private static let unsaid: Set<Character> = [
        ".", ",", ":", ";", "…", "'", "’", "‘", "\"", "“", "”", "(", ")", "/", "!", "?", "–", "—", "_",
    ]
}

extension Sight {
    /// Whether the user can see `control`: its middle is on the display, and in the window when known.
    /// A browser can leave one scrolled out of view as a sliver at the window's edge.
    fileprivate func shows(_ control: AppControl) -> Bool {
        guard control.frame.width > 2, control.frame.height > 2 else { return false }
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
