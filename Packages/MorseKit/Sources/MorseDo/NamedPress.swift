import ApplicationServices
import Foundation
import MorseContext

/// "Click Reply": a control asked for by its own name, which needs no planner. Only a request
/// that is nothing but a press word and the whole name of exactly one control on screen counts.
/// A local request ends with a question if the match cannot be verified.
package enum NamedPress {
    /// While one is pressed: nobody saw the screen for it but Morse, so it must still show once the gate is done.
    enum Verification: Sendable {
        case planned
        case local(String, any Observer)
    }
    @TaskLocal static var pressing: Verification?

    static var local: Bool {
        if case .local = pressing { return true }
        return false
    }

    static let verbs: Set<String> = ["click", "press", "tap", "hit"]
    /// A field takes focus or text, not a press, and a pop-up button's options are the planner's to read.
    static let pressable: Set<String> = [
        "button", "link", "tab", "checkbox", "radio button", "switch", "menu item", "disclosure triangle",
    ]
    /// What people call a control after its name: "the Reply button".
    static let kinds: [String: Set<String>] = [
        "button": ["button", "radio button"], "link": ["link"],
        "tab": ["tab", "radio button"], "checkbox": ["checkbox"], "switch": ["switch", "checkbox"],
    ]

    /// Keep key chords and multi-step requests on the regular planning path.
    package static func requested(_ request: String) -> Bool {
        readings(request) != nil
    }

    // A completion is directional. Only a known unchecked box may be toggled.
    // Keep this out of requested() so unmatched tasks retain their planner.
    fileprivate static func completion(_ request: String) -> String? {
        guard let match = request.lowercased().wholeMatch(of: /mark ([\p{L}\p{N}]+(?: [\p{L}\p{N}]+)*) as done\.?/),
            !match.1.split(separator: " ").contains(where: {
                ["and", "then", "or", "except", "unless", "if"].contains($0)
            })
        else { return nil }
        return String(match.1)
    }

    static func control(_ request: String, on sight: Sight) -> AppControl? {
        // One that wasn't read could have the same name; one behind another app isn't what the user sees.
        guard !sight.partial, sight.front == nil else { return nil }
        let item = completion(request)
        guard let readings = item.map({ [Reading(name: words($0), roles: ["checkbox"])] }) ?? readings(request)
        else { return nil }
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
        if let item {
            guard found.count == 1, control.label?.lowercased() == item, control.value == "0" else { return nil }
        }
        if let handles = sight.handles {
            guard handles.isEnabled(control.number) == true, let element = handles.element(control.number),
                found.allSatisfy({ item in
                    guard let other = handles.element(item.number) else { return false }
                    return CFEqual(element, other)
                })
            else { return nil }
        }
        // A sidebar row "Archive" next to the button could be the one meant. Text inside the control is its own.
        let elsewhere = sight.words.contains { word in
            !control.frame.insetBy(dx: -1, dy: -1).contains(word.frame)
                && readings.contains { $0.name == words(word.text) }
        }
        return elsewhere ? nil : control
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
        let polite = words.last == "please"
        if polite { words.removeLast() }
        guard let verb = words.first, verbs.contains(verb) else { return nil }
        words.removeFirst()
        let instruction = request.lowercased().replacing(/\s(?:["“][^"”]+["”]|‘[^’]+’|'[^']+')/, with: " label")
        // “Save and Close button” names one control. A second instruction outside the name still counts.
        let compound = instruction.firstMatch(
            of:
                /\band\s+(?:click|press|tap|hit|type|send|say|write|open|paste|choose|select|scroll|enter|reply|tell|wait|close)\b/
        )
        guard !instruction.contains(/\b(?:then|twice|three times)\b/),
            compound.map({ match in
                let tail = Self.words(String(instruction[match.range.upperBound...])).dropLast(polite ? 1 : 0)
                return tail.count == 1 && kinds[tail[0]] != nil
            }) ?? true
        else { return nil }
        var names = [words]
        for filler in ["on", "the"] where words.count > 1 && words[0] == filler {
            words.removeFirst()
            names.append(words)
        }
        // "Press delete" is the key; "press the delete button" isn't.
        guard !words.isEmpty, verb == "click" || !isKey(words) else { return nil }
        // "Click yes please" is "Yes" said politely, or "Yes please".
        if polite { names += names.map { $0 + ["please"] } }
        return names.map { Reading(name: $0) }
            + names.compactMap { name in
                guard name.count > 1, let roles = name.last.flatMap({ kinds[$0] }) else { return nil }
                return Reading(name: name.dropLast(), roles: roles)
            }
    }

    private static func isNamed(_ control: AppControl, _ name: [String]) -> Bool {
        // One that was cut short may go on differently: "Q3 report, draft…".
        [control.label, control.title].contains { text in
            text.map { $0.count < AppControls.longest && words($0) == name } ?? false
        }
    }

    private static func isKey(_ words: [String]) -> Bool {
        var parts = words[...]
        if parts.last == "key" { parts = parts.dropLast() }
        if parts.last == "arrow", let direction = parts.dropLast().last, KeyCodes.aliases["arrow" + direction] != nil {
            parts = parts.dropLast()
        }
        var modifiers: [String] = []
        while let first = parts.first, KeyCodes.modifiers[first] != nil {
            modifiers.append(parts.removeFirst())
            if parts.count > 1, parts.first == "+" || parts.first == "plus" { parts.removeFirst() }
        }
        if parts.isEmpty { return !modifiers.isEmpty }
        // Page Down, Command Plus and cmd++ use the same key table as the executor.
        return KeyCodes.chord((modifiers + [parts.joined()]).joined(separator: "+")) != nil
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
    /// Whether `control` is in view: its middle is on the display and in the window, as far as each is known.
    /// A browser can leave one scrolled out of view as a sliver at the window's edge.
    fileprivate func shows(_ control: AppControl) -> Bool {
        guard control.frame.width > 2, control.frame.height > 2 else { return false }
        let middle = CGPoint(x: control.frame.midX, y: control.frame.midY)
        let within = [windowFrame, geometry?.display].compactMap { $0 }
        return !within.isEmpty && within.allSatisfy { $0.contains(middle) }
    }
}

extension AgentRun.State {
    /// A local miss ends here. A planner turn would share an observation the user never requested.
    mutating func localPress() async throws -> AgentRun.Ending {
        guard run.quick, !run.executor.answersOnly, NamedPress.requested(run.task) else {
            return .asked("Which app should I open? Please name it.", choices: [])
        }
        try Task.checkCancellation()
        let looking = clock.now
        let sight = try await run.observer.observeControls()
        try Task.checkCancellation()
        let took = Self.ms(clock.now - looking)
        record(.observe, took: took) { .observed(sight, turn: 1, at: $0, took: took) }
        switch try await pressNamed(run.task, on: sight) {
        case .done(let ending): return ending
        case .lookAgain(let tally) where tally.changed:
            return .done("I couldn’t verify the press. Check the app before trying again.")
        case .lookAgain, .plan:
            return .asked("Which control? Make sure it’s visible and name it exactly.", choices: [])
        }
    }

    enum Pressed {
        /// Pressed, and nothing more was asked.
        case done(AgentRun.Ending)
        /// Refused, or the user added something: the planner carries on from a new look.
        case lookAgain(ReplyTally)
        /// Not a control asked for by name.
        case plan
    }

    /// Presses the control `request` names, behind the same gate as a planner's step.
    mutating func pressNamed(_ request: String, on sight: Sight) async throws -> Pressed {
        let verification: NamedPress.Verification =
            run.planner == nil || NamedPress.completion(request) != nil ? .local(request, run.observer) : .planned
        return try await NamedPress.$pressing.withValue(verification) {
            try await verifiedPress(request, on: sight)
        }
    }

    private mutating func verifiedPress(_ request: String, on sight: Sight) async throws -> Pressed {
        let replies = RunReplies.current
        guard replies?.pending != true, let control = NamedPress.control(request, on: sight) else { return .plan }
        do {
            guard try await run.executor.shows(control.number, on: sight) else { return .plan }
        } catch is StepRefusal {
            // It moved or changed since the look.
            return .lookAgain(ReplyTally())
        }
        noteAsked(on: sight)
        var tally = ReplyTally()
        let line = PlannedLine.command(.pressControl(control.number), line: "press #\(control.number)")
        let outcome = try await handle(line, on: sight, tally: &tally)
        guard outcome == .next, replies?.finishIfEmpty() != false else {
            return .lookAgain(tally)
        }
        return .done(.done("Pressed “\(control.label ?? request)”."))
    }
}
