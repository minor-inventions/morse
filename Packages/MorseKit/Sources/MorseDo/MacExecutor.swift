import AppKit
import Foundation
import MorseContext
import MorseDecide

/// Carries each command out on this Mac: pointer and keys through `input` (Background or
/// Drive), `#N` through Accessibility on the very control the planner was told about, and
/// `open` through `Opener`. Every refusal says why, so the planner can try another way.
/// Right before input it checks where it lands: never a password manager's or Morse's window,
/// never keys into a password field, and in Drive mode keys only while the app is in front.
public struct MacExecutor: CommandExecutor {
    public let input: any InputDriver
    public let opener: Opener
    public let controls: any ControlActing
    public let windows: any WindowFinder
    public let targets: any TargetReader
    /// The app in front, where Drive mode's keys go.
    public let front: @Sendable () async -> Int32?
    /// Shows a `say` line to the user.
    public let say: @Sendable (String) -> Void
    /// Draws a guide mark on screen.
    public let show: @Sendable (Pointing) -> Void

    public init(
        input: any InputDriver, opener: Opener = Opener(), controls: any ControlActing = AccessibilityControls(),
        windows: any WindowFinder = MacWindows(), targets: any TargetReader = MacTargets(),
        front: @escaping @Sendable () async -> Int32? = {
            await MainActor.run { NSWorkspace.shared.frontmostApplication?.processIdentifier }
        },
        say: @escaping @Sendable (String) -> Void, show: @escaping @Sendable (Pointing) -> Void = { _ in }
    ) {
        self.show = show
        self.input = input
        self.opener = opener
        self.controls = controls
        self.windows = windows
        self.targets = targets
        self.front = front
        self.say = say
    }

    public var isLive: Bool { true }
    public var reachesBehind: Bool { input.reachesBehind }

    public func verifies(_ command: AgentCommand, on observation: Sight) -> Bool {
        guard reachesBehind, case .typeInto(let number, let text) = command,
            let control = observation.control(number)
        else { return false }
        return (control.value ?? "").isEmpty && ReadBack.plainly(text)
            && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    public func prepare(_ observation: Sight) async {
        await input.prepare(pid: observation.pid)
    }

    public func perform(_ command: AgentCommand, on observation: Sight) async throws -> String {
        switch command {
        case .move(let pixel):
            let point = try place(pixel, observation)
            try await input.move(to: point)
            return "moved the pointer to \(Self.written(point))"
        case .click(let pixel, let button, let count):
            let point = try place(pixel, observation)
            try await input.click(at: point, button: button, count: count)
            return "clicked \(button.rawValue) at \(Self.written(point))" + (count > 1 ? " ×\(count)" : "")
        case .double(let pixel):
            let point = try place(pixel, observation)
            try await input.click(at: point, button: .left, count: 2)
            return "double-clicked at \(Self.written(point))"
        case .drag(let from, let to):
            let start = try place(from, observation)
            let end = try place(to, observation)
            try await input.drag(from: start, to: end)
            return "dragged from \(Self.written(start)) to \(Self.written(end))"
        case .scroll(let pixel, let dx, let dy):
            let point = try place(pixel, observation)
            try await input.scroll(at: point, dx: dx, dy: dy)
            return "scrolled \(dy) down, \(dx) right at \(Self.written(point))"
        case .type(let text):
            try await input.type(text, pid: try await keys(observation))
            return "typed \(text.count) characters"
        case .press(let chord):
            try await input.press(chord, pid: try await keys(observation))
            return "pressed \(chord.written)"
        case .pressControl(let number):
            let control = try Self.control(number, observation)
            if try await controls.press(number, in: observation) {
                return "pressed #\(number)"
            }
            // Some controls (most in Chrome) don't take AXPress: click their middle instead,
            // when that's where the app's own window is, not one covering it.
            let middle = CGPoint(x: control.frame.midX, y: control.frame.midY)
            guard let window = window(at: middle), window.pid == observation.pid, !window.isPrivate else {
                throw StepRefusal("#\(number) doesn't take a press, and another window covers it")
            }
            // The gate judged this control, so the click may land on nothing else: not a banner over it.
            guard try await controls.reaches(number, at: middle, in: observation) else {
                throw StepRefusal("#\(number) doesn't take a press, and something may cover it: click what you see")
            }
            if RunReplies.current?.pending == true { throw StepRefusal("the user changed the request") }
            try await input.click(at: middle, button: .left, count: 1)
            return "clicked #\(number)"
        case .focus(let number):
            let control = try Self.control(number, observation)
            guard !control.secure else { throw StepRefusal("#\(number) is a password field: the user types those") }
            try await controls.focus(number, in: observation)
            return "focused #\(number)"
        case .typeInto(let number, let text):
            let control = try Self.control(number, observation)
            guard !control.secure else { throw StepRefusal("#\(number) is a password field: the user types those") }
            guard SafetyGate.textRoles.contains(AppControls.role(named: control.role)) else {
                throw StepRefusal("#\(number) isn't a text field: press it, or type into a field")
            }
            // A field already holding text is set whole; an empty one is typed into, so web
            // pages see real key events.
            if let value = control.value, !value.isEmpty,
                try await controls.set(number, to: text, in: observation)
            {
                return "set #\(number) to \(text.count) characters"
            }
            try await controls.focus(number, in: observation)
            var selected = true
            if let value = control.value, !value.isEmpty {
                // A set taken late leaves the text in place, and typing it again blanks the field.
                if try await controls.holds(number, text, in: observation) {
                    return "set #\(number) to \(text.count) characters"
                }
                // Cua's ⌘A selects nothing in a window behind others: the text would be added on.
                selected = try await controls.selectAll(number, in: observation)
            }
            // Another edit can autofill a later field in the same reply. Recheck the
            // original handle after focus, even if it was blank in the planner's picture.
            let verify = verifies(command, on: observation)
            if verify, try await !controls.readyForTyping(number, in: observation) {
                throw StepRefusal("#\(number) must be empty and focused. Look again before typing.")
            }
            let pid = try await keys(observation)
            if !selected { try await input.press(KeyChord([.command], "a"), pid: pid) }
            try Task.checkCancellation()
            if RunReplies.current?.pending == true { throw StepRefusal("the user changed the request") }
            try await input.type(text, pid: pid)
            if verify { try await verifyTyping(text, number, observation) }
            return "typed \(text.count) characters into #\(number)"
        case .open(let target):
            return try await opener.open(target)
        case .wait(let ms):
            try await Task.sleep(for: .milliseconds(ms))
            return "waited \(ms) ms"
        case .say(let text):
            say(text)
            return "said it"
        case .show(let mark):
            let pointing = try Pointing.find(mark, on: observation)
            show(pointing)
            if case .control(let number) = mark.target { return "\(pointing.effect) #\(number)" }
            return "\(pointing.effect) a spot"
        case .ask(let question, _):
            say(question)
            return "asked"
        case .done(let summary):
            if let summary { say(summary) }
            return "finished"
        }
    }

    /// The screen point under `pixel`, refused where there's no window to take it or on a
    /// window Morse never acts on. Drive's real input lands on whatever is on top there (a
    /// menu, the Dock); Background's goes to the ordinary window under it.
    private func place(_ pixel: PixelPoint, _ observation: Sight) throws -> CGPoint {
        let point = try Self.point(pixel, observation)
        guard let window = window(at: point) else { throw StepRefusal("there's no window at that point") }
        if window.isPrivate {
            throw StepRefusal("that point is on a password manager or on Morse: the user does that")
        }
        return point
    }

    /// The window that takes a click at `point`: in Drive mode the one on top; Background
    /// clicks reach the app's own window behind others.
    private func window(at point: CGPoint) -> CuaWindowRef? {
        input.reachesBehind ? windows.window(at: point) : windows.topmost(at: point)
    }

    /// A posted keystroke can take a moment to appear. Retry the read only, never the input.
    private func verifyTyping(_ text: String, _ number: Int, _ observation: Sight) async throws {
        for attempt in 0..<2 {
            try Task.checkCancellation()
            do {
                if try await controls.holds(number, text, in: observation) { return }
            } catch is StepRefusal {
                break
            }
            if attempt == 0 { try await Task.sleep(for: .milliseconds(150)) }  // timing-ok: delayed field update
        }
        throw StepRefusal(
            "typed once into #\(number) but unverified. Check the new picture before repeating.", inputPosted: true)
    }

    /// The app keys go to, checked right before they're sent: never into a password field,
    /// and in Drive mode, where keys go to the app in front, only while that's the app worked in.
    private func keys(_ observation: Sight) async throws -> Int32 {
        guard let pid = observation.pid else { throw StepRefusal("no app to send keys to") }
        guard pid != getpid() else { throw StepRefusal("Morse never types into its own windows") }
        if !input.reachesBehind, await front() != pid {
            throw StepRefusal("in Drive mode keys go to the app in front, and \(observation.app ?? "this app") isn't")
        }
        if await targets.focus(pid: pid)?.role == kAXSecureTextFieldSubrole {
            throw StepRefusal("a password field has focus: the user types those")
        }
        return pid
    }

    static func point(_ pixel: PixelPoint, _ observation: Sight) throws -> CGPoint {
        guard let geometry = observation.geometry else { throw StepRefusal("no picture this turn, so no pixels") }
        guard let point = geometry.point(pixel) else { throw StepRefusal("that point is outside the picture") }
        return point
    }

    static func control(_ number: Int, _ observation: Sight) throws -> AppControl {
        guard let control = observation.control(number) else { throw StepRefusal("there's no control #\(number)") }
        return control
    }

    static func written(_ point: CGPoint) -> String {
        "(\(DryRunExecutor.number(point.x)), \(DryRunExecutor.number(point.y))) pt"
    }
}

/// Acts on `#N` controls.
public protocol ControlActing: Sendable {
    /// False when the control doesn't take a press; throws when it can't be found.
    func press(_ number: Int, in observation: Sight) async throws -> Bool
    /// Whether a click at `point` lands on the control.
    func reaches(_ number: Int, at point: CGPoint, in observation: Sight) async throws -> Bool
    func focus(_ number: Int, in observation: Sight) async throws
    /// False when the field doesn't take a value, or didn't keep it.
    func set(_ number: Int, to text: String, in observation: Sight) async throws -> Bool
    /// Selects all of the field's text; false when it can't.
    func selectAll(_ number: Int, in observation: Sight) async throws -> Bool
    /// Whether this exact field has focus and is still empty after taking focus.
    func readyForTyping(_ number: Int, in observation: Sight) async throws -> Bool
    /// Whether the field reads as `text` now.
    func holds(_ number: Int, _ text: String, in observation: Sight) async throws -> Bool
}

/// Through Accessibility, on the handle read with the controls: never a control found again
/// by number, which could be another one by now. One that moved since is refused.
public struct AccessibilityControls: ControlActing {
    public init() {}

    public func press(_ number: Int, in observation: Sight) async throws -> Bool {
        let element = try handle(number, observation)
        // Until something turns on its full accessibility, Chrome answers a press with success
        // and does nothing. It doesn't list the press then, so that's a control to click.
        var actions: CFArray?
        if AXUIElementCopyActionNames(element, &actions) == .success, let names = actions as? [String],
            !names.contains(kAXPressAction)
        {
            return false
        }
        let result = AXUIElementPerformAction(element, kAXPressAction as CFString)
        if result == .actionUnsupported { return false }
        // A press that opens a menu or a dialog can answer only once that closes.
        guard result != .cannotComplete else {
            throw StepRefusal("#\(number) may have been pressed: look before pressing it again", inputPosted: true)
        }
        guard result == .success else { throw StepRefusal("#\(number) didn't respond") }
        return true
    }

    public func reaches(_ number: Int, at point: CGPoint, in observation: Sight) async throws -> Bool {
        let element = try handle(number, observation)
        guard let pid = observation.pid else { return false }
        return try await ScreenReader.reaches(element, at: point, pid: pid)
    }

    public func focus(_ number: Int, in observation: Sight) async throws {
        let element = try handle(number, observation)
        guard AXUIElementSetAttributeValue(element, kAXFocusedAttribute as CFString, kCFBooleanTrue) == .success
        else { throw StepRefusal("#\(number) can't take focus") }
    }

    /// Chrome takes a new value a few milliseconds after saying it did (6–30 ms measured), so
    /// the read waits up to 300 ms. Read too soon, the typed fallback ran on text already in
    /// place, and Cua Driver, seeing it there, sent only a space and a delete: a blank field.
    public func set(_ number: Int, to text: String, in observation: Sight) async throws -> Bool {
        let element = try handle(number, observation)
        guard AXUIElementSetAttributeValue(element, kAXValueAttribute as CFString, text as CFString) == .success
        else { return false }
        return try await Self.settles(Self.trimmed(text)) { ScreenReader.string(element, kAXValueAttribute) }
    }

    public func readyForTyping(_ number: Int, in observation: Sight) async throws -> Bool {
        // Chrome can acknowledge AXFocused before publishing the new focus.
        // Poll just that flag. Never refocus or wait for existing text to go away.
        let element = try handle(number, observation)
        let deadline = ContinuousClock.now + .milliseconds(150)
        while ScreenReader.Attributes(element, [kAXFocusedAttribute])?.focused != true {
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

    public func holds(_ number: Int, _ text: String, in observation: Sight) async throws -> Bool {
        let element = try handle(number, observation)
        return try fieldValue(element, number: number).map(Self.trimmed) == Self.trimmed(text)
    }

    private func fieldValue(_ element: AXUIElement, number: Int) throws -> String? {
        guard let kind = ScreenReader.kind(of: element), !kind.secure, SafetyGate.textRoles.contains(kind.role) else {
            throw StepRefusal("#\(number) is no longer a readable text field")
        }
        var raw: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXValueAttribute as CFString, &raw) == .success else {
            return nil
        }
        return raw as? String
    }

    /// Reads until `read` gives `wanted`, `tries` times `every` apart: false if it never does.
    static func settles(
        _ wanted: String, tries: Int = 30, every: Duration = .milliseconds(10), read: () -> String?
    ) async throws -> Bool {
        for attempt in 1...tries {
            if (read() ?? "") == wanted { return true }
            if attempt < tries { try await Task.sleep(for: every) }
        }
        return false
    }

    private static func trimmed(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    public func selectAll(_ number: Int, in observation: Sight) async throws -> Bool {
        let element = try handle(number, observation)
        var count: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXNumberOfCharactersAttribute as CFString, &count) == .success,
            let length = (count as? NSNumber)?.intValue, length > 0
        else { return false }
        var range = CFRange(location: 0, length: length)
        guard let value = AXValueCreate(.cfRange, &range) else { return false }
        return AXUIElementSetAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, value) == .success
    }

    private func handle(_ number: Int, _ observation: Sight) throws -> AXUIElement {
        guard let control = observation.control(number), let handles = observation.handles,
            handles.pid == observation.pid, let element = handles.element(number)
        else {
            throw StepRefusal("there's no control #\(number)")
        }
        AXUIElementSetMessagingTimeout(element, 0.25)
        guard let frame = ScreenReader.frame(of: element), Self.same(frame, control.frame) else {
            throw StepRefusal("#\(number) moved or closed since the picture: look again")
        }
        // The gate judged the name it was read with: a "Continue" that became "Pay" is refused.
        guard control.secure || AppControls.label(of: element) == control.label else {
            throw StepRefusal("#\(number) changed since the picture: look again")
        }
        return element
    }

    static func same(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.minX - b.minX) <= 2 && abs(a.minY - b.minY) <= 2 && abs(a.width - b.width) <= 2
            && abs(a.height - b.height) <= 2
    }
}

extension GatedExecutor {
    public func verifies(_ command: AgentCommand, on observation: Sight) -> Bool {
        inner.verifies(command, on: observation)
    }

    /// Carries out steps on this Mac with `input`, behind the safety gate. Drive's real input,
    /// which doesn't reach behind other windows, is checked against what's on top there.
    public static func onMac(
        input: any InputDriver, decider: (any Decider)?, opener: Opener = Opener(),
        confirm: @escaping @Sendable (Confirmation) async -> Bool,
        say: @escaping @Sendable (String) -> Void, show: @escaping @Sendable (Pointing) -> Void = { _ in }
    ) -> GatedExecutor {
        let gate = SafetyGate(decisions: Decisions(model: decider), targets: MacTargets(topmost: !input.reachesBehind))
        return GatedExecutor(
            MacExecutor(input: input, opener: opener, say: say, show: show), gate: gate, confirm: confirm)
    }
}
