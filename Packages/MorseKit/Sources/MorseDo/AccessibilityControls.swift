import ApplicationServices
import Foundation
import MorseContext

/// Acts on `#N` controls.
public protocol ControlActing: Sendable {
    /// False when the control doesn't take a press; throws when it can't be found, or never
    /// confirmed the press.
    func press(_ number: Int, in observation: Sight) async throws -> Bool
    /// Whether something else lies over its middle, and would get a click there.
    func covered(_ number: Int, in observation: Sight) async throws -> Bool
    /// Whether the control itself is what shows at its middle: false when that can't be told.
    func isOnTop(_ number: Int, in observation: Sight) async throws -> Bool
    func focus(_ number: Int, in observation: Sight) async throws
    func set(_ number: Int, to text: String, in observation: Sight) async throws -> SetOutcome
    /// Selects all of the field's text; false when it can't.
    func selectAll(_ number: Int, in observation: Sight) async throws -> Bool
    /// Whether this exact field has focus and is still empty after taking focus.
    func readyForTyping(_ number: Int, in observation: Sight) async throws -> Bool
    /// Confirm this exact field and its contents immediately before sending keys.
    func canType(_ number: Int, in observation: Sight, requireSelection: Bool) throws -> Bool
    func checkbox(_ number: Int, in observation: Sight) throws -> Bool?
    /// Whether the field reads as `text` now.
    func holds(_ number: Int, _ text: String, in observation: Sight) async throws -> Bool
    /// The options of the menu it just opened, closed again; nil when a press opened none.
    func options(_ number: Int, in observation: Sight) async throws -> [String]?
    /// Picks from the menu it opens; refuses, naming what's there, when that isn't an option.
    func choose(_ number: Int, _ option: String, in observation: Sight) async throws
}

extension ControlActing {
    public func checkbox(_ number: Int, in observation: Sight) throws -> Bool? { nil }
    public func canType(_ number: Int, in observation: Sight, requireSelection: Bool) throws -> Bool { false }
    public func options(_ number: Int, in observation: Sight) async throws -> [String]? { nil }
    public func choose(_ number: Int, _ option: String, in observation: Sight) async throws {
        throw StepRefusal("#\(number) has no menu to choose from here")
    }
    public func covered(_ number: Int, in observation: Sight) async throws -> Bool { false }
}

extension ControlActing {
    public func isOnTop(_ number: Int, in observation: Sight) async throws -> Bool { false }
}

/// What became of setting a field's whole value.
public enum SetOutcome: Sendable {
    case kept
    /// The field took it, but doesn't read back as it: it may show late, or changed.
    case unconfirmed
    /// The field doesn't take a value.
    case refused
}

/// Through Accessibility, on the handle read with the controls: never a control found again
/// by number, which could be another one by now. One that moved since is refused.
public struct AccessibilityControls: ControlActing {
    let calls: AccessibilityCalls

    public init() { self.init(calls: AccessibilityCalls()) }
    init(calls: AccessibilityCalls) { self.calls = calls }

    public func press(_ number: Int, in observation: Sight) async throws -> Bool {
        let element = try handle(number, observation)
        // Chrome that has only just begun to describe a page lists its buttons without a press, and still
        // answers that one worked: nothing happens.
        let pressable = calls.offers(element, kAXPressAction)
        if NamedPress.local {
            guard pressable == true, observation.handles?.isEnabled(number) == true else { return false }
        } else if pressable == false {
            // A click does for a button, but the driver won't open a page's pop-up with one.
            guard try await describedMenu(element) else { return false }
            // That took a while: it must still be the pop-up the gate judged.
            _ = try handle(number, observation)
            guard let kind = calls.kind(element), !kind.secure, Self.menuRoles.contains(kind.role) else {
                throw StepRefusal("#\(number) changed since the picture: look again")
            }
        }
        try GatedExecutor.stillWanted()
        let answer = calls.perform(element, kAXPressAction)
        switch Delivery(answer) {
        case .delivered: return true
        case .refused:
            if answer == .actionUnsupported { return false }
            throw StepRefusal("#\(number) didn't respond")
        case .uncertain:
            // It may have opened its menu all the same.
            if observation.control(number).map(Self.opensMenu) == true, try await opened(element) != nil {
                close(element)
            }
            throw StepRefusal(
                "#\(number) never confirmed the press, so it may have happened: look before pressing it again",
                inputPosted: true)
        }
    }

    public func covered(_ number: Int, in observation: Sight) async throws -> Bool {
        let element = try handle(number, observation)
        guard let control = observation.control(number), let pid = observation.pid else { return false }
        return calls.covered(element, CGPoint(x: control.frame.midX, y: control.frame.midY), pid)
    }

    public func isOnTop(_ number: Int, in observation: Sight) async throws -> Bool {
        guard let control = observation.control(number) else { return false }
        let middle = CGPoint(x: control.frame.midX, y: control.frame.midY)
        return try await calls.isOnTop(try handle(number, observation), middle)
            && observation.handles?.isEnabled(number) == true
    }

    public func focus(_ number: Int, in observation: Sight) async throws {
        let element = try handle(number, observation)
        try GatedExecutor.stillWanted()
        switch Delivery(calls.set(element, kAXFocusedAttribute, kCFBooleanTrue)) {
        case .delivered: return
        case .refused: throw StepRefusal("#\(number) can't take focus")
        case .uncertain:
            guard try await shows({ calls.focused(element) }) else {
                throw StepRefusal(
                    "#\(number) never confirmed taking focus: look before typing", inputPosted: true,
                    selectionOnly: true)
            }
        }
    }

    /// Chrome takes a new value a few milliseconds after saying it did (6–30 ms measured), so
    /// the read waits up to 300 ms. Read too soon, the typed fallback ran on text already in
    /// place, and Cua Driver, seeing it there, sent only a space and a delete: a blank field.
    public func set(_ number: Int, to text: String, in observation: Sight) async throws -> SetOutcome {
        let element = try handle(number, observation)
        if let control = observation.control(number), SafetyGate.valueOnly(control, text: text) {
            guard try fieldValue(element, number: number) == (control.value ?? "") else {
                throw StepRefusal("The draft changed or couldn't be read. Look again before editing.")
            }
        }
        try GatedExecutor.stillWanted()
        // Poll only the original element, checking its kind before each read. Revalidate
        // its frame and name on a match so slow AX calls don't consume the polling budget.
        let read = { () -> String? in
            guard let value = try? fieldValue(element, number: number) else { return nil }
            if value == text, (try? handle(number, observation)) == nil { return nil }
            return value
        }
        switch Delivery(calls.set(element, kAXValueAttribute, text as CFString)) {
        case .delivered:
            let kept = try await Self.settles(text, read: read)
            return kept ? .kept : .unconfirmed
        case .refused: return .refused
        case .uncertain:
            // Spaces count: an edit to them alone may be what was lost.
            guard try await shows({ read().map { $0 == text } }) else {
                throw StepRefusal(
                    "#\(number) may already hold the text: look before typing it again", inputPosted: true)
            }
            return .kept
        }
    }

    public func readyForTyping(_ number: Int, in observation: Sight) async throws -> Bool {
        // Chrome can acknowledge AXFocused before publishing the new focus.
        // Poll just that flag. Never refocus or wait for existing text to go away.
        let element = try handle(number, observation)
        let deadline = ContinuousClock.now + .milliseconds(150)
        while calls.focused(element) != true {
            guard ContinuousClock.now < deadline else { return false }
            try await Task.sleep(for: .milliseconds(10))
        }
        return try Self.isBlank(fieldValue(handle(number, observation), number: number))
    }

    static func isBlank(_ value: String?) throws -> Bool {
        guard let value else {
            throw StepRefusal("unable to confirm this field is empty. Do not repeat the same edit. Ask for help.")
        }
        return trimmed(value).isEmpty
    }

    public func canType(_ number: Int, in observation: Sight, requireSelection: Bool) throws -> Bool {
        let element = try handle(number, observation)
        guard let pid = observation.pid, let control = observation.control(number), !control.secure,
            let kind = calls.kind(element), !kind.secure, SafetyGate.textRoles.contains(kind.role)
        else { return false }
        if requireSelection {
            var all = CFRange(location: 0, length: (control.value ?? "").utf16.count)
            guard let expected = AXValueCreate(.cfRange, &all),
                let selected = calls.value(element, kAXSelectedTextRangeAttribute), CFEqual(selected, expected)
            else { return false }
        }
        guard let current = try fieldValue(element, number: number), current == (control.value ?? ""),
            let focused = calls.focusedElement(pid), CFEqual(focused, element)
        else { return false }
        return true
    }

    public func holds(_ number: Int, _ text: String, in observation: Sight) async throws -> Bool {
        let element = try handle(number, observation)
        guard let value = try fieldValue(element, number: number) else {
            throw StepRefusal("The field couldn't be read.")
        }
        return value == text
    }

    public func checkbox(_ number: Int, in observation: Sight) throws -> Bool? {
        guard observation.control(number)?.secure == false else { return nil }
        let element = try handle(number, observation)
        guard let kind = calls.kind(element), !kind.secure, kind.role == kAXCheckBoxRole,
            let raw = calls.value(element, kAXValueAttribute)
        else { return nil }
        switch (raw as? NSNumber)?.stringValue ?? (raw as? String) {
        case "0": return false
        case "1": return true
        default: return nil
        }
    }

    private func fieldValue(_ element: AXUIElement, number: Int) throws -> String? {
        guard let kind = calls.kind(element), !kind.secure, SafetyGate.textRoles.contains(kind.role) else {
            throw StepRefusal("#\(number) is no longer a readable text field")
        }
        return calls.value(element, kAXValueAttribute) as? String
    }

    /// Reads until `read` gives `wanted`, `tries` times `every` apart: false if it never does.
    static func settles(
        _ wanted: String, tries: Int = 30, every: Duration = .milliseconds(10), read: () -> String?
    ) async throws -> Bool {
        for attempt in 1...tries {
            if read() == wanted { return true }
            if attempt < tries { try await Task.sleep(for: every) }
        }
        return false
    }

    /// After an uncertain write: whether the app shows that it landed. It gets 300 ms, and three
    /// reads, one of them after that: a Mac too busy to run Morse on time never cuts it short. A
    /// read it doesn't answer (nil) ends the wait. An app that takes nearly the whole messaging
    /// timeout for each read holds it up 0.8 s, or 1.1 s with the length that settles a selection.
    private func shows(_ landed: () -> Bool?) async throws -> Bool {
        let deadline = calls.clock.now + .milliseconds(300)
        var reads = 0
        while true {
            reads += 1
            let last = reads >= 3 && calls.clock.now >= deadline
            let answer = landed()
            if answer == true { return true }
            // A stop during the read ends the run: it's not this step's refusal.
            try Task.checkCancellation()
            if answer == nil || last { return false }
            try await calls.clock.sleep(for: .milliseconds(10))
        }
    }

    private static func trimmed(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    public func selectAll(_ number: Int, in observation: Sight) async throws -> Bool {
        let element = try handle(number, observation)
        let count = { (calls.value(element, kAXNumberOfCharactersAttribute) as? NSNumber)?.intValue }
        guard let length = count(), length > 0 else { return false }
        var range = CFRange(location: 0, length: length)
        guard let value = AXValueCreate(.cfRange, &range) else { return false }
        try GatedExecutor.stillWanted()
        switch Delivery(calls.set(element, kAXSelectedTextRangeAttribute, value)) {
        case .delivered: return true
        case .refused: return false
        case .uncertain:
            // Still all of the text? Counted after the range, so text added in between shows.
            let selected = { () -> Bool? in
                guard let range = calls.value(element, kAXSelectedTextRangeAttribute) else { return nil }
                guard CFEqual(range, value) else { return false }
                return count() == length ? true : nil
            }
            guard try await shows(selected) else {
                throw StepRefusal(
                    "#\(number) never confirmed selecting its text: look before typing", inputPosted: true,
                    selectionOnly: true)
            }
            return true
        }
    }

    func handle(_ number: Int, _ observation: Sight) throws -> AXUIElement {
        guard let control = observation.control(number), let handles = observation.handles,
            handles.pid == observation.pid, let element = handles.element(number)
        else {
            throw StepRefusal("there's no control #\(number)")
        }
        AXUIElementSetMessagingTimeout(element, 0.25)
        guard let frame = calls.frame(element), Self.same(frame, control.frame) else {
            throw StepRefusal("#\(number) moved or closed since the picture: look again")
        }
        // The gate judged the name it was read with: a "Continue" that became "Pay" is refused.
        guard control.secure || calls.label(element) == control.label else {
            throw StepRefusal("#\(number) changed since the picture: look again")
        }
        // A missing label can also mean the field became secure. Check its kind independently.
        let expected = AppControls.role(named: control.role)
        if !control.secure, SafetyGate.textRoles.contains(expected) {
            // A search field may be a text field with the search subrole.
            guard let kind = calls.kind(element), !kind.secure,
                kind.role == expected || (expected == "AXSearchField" && kind.role == kAXTextFieldRole)
            else { throw StepRefusal("#\(number) changed since the picture: look again") }
        }
        return element
    }

    static func same(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.minX - b.minX) <= 2 && abs(a.minY - b.minY) <= 2 && abs(a.width - b.width) <= 2
            && abs(a.height - b.height) <= 2
    }
}
