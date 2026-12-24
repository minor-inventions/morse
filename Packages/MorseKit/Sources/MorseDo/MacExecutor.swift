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
    /// The Mac's calendars, for `calendar` lines.
    public let calendar: CalendarDesk?
    /// Told what each step is about to do, just before it does it: the companion cursor.
    /// Called without waiting, so a step is never held up for a drawing.
    public let activity: @Sendable (Activity) -> Void

    public init(
        input: any InputDriver, opener: Opener = Opener(), controls: any ControlActing = AccessibilityControls(),
        windows: any WindowFinder = MacWindows(), targets: any TargetReader = MacTargets(),
        front: @escaping @Sendable () async -> Int32? = {
            await MainActor.run { NSWorkspace.shared.frontmostApplication?.processIdentifier }
        },
        say: @escaping @Sendable (String) -> Void, show: @escaping @Sendable (Pointing) -> Void = { _ in },
        calendar: CalendarDesk? = nil, activity: @escaping @Sendable (Activity) -> Void = { _ in }
    ) {
        self.calendar = calendar
        self.show = show
        self.activity = activity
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
        if let shown = Activity.of(command, on: observation) { activity(shown) }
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
            // Some controls (many web links) don't take AXPress: click their middle instead,
            // when that's where the app's own window is, not one covering it.
            let middle = CGPoint(x: control.frame.midX, y: control.frame.midY)
            guard let window = window(at: middle), window.pid == observation.pid, !window.isPrivate else {
                throw StepRefusal("#\(number) doesn't take a press, and another window covers it")
            }
            try GatedExecutor.stillWanted()
            try await input.click(at: middle, button: .left, count: 1)
            return "clicked #\(number)"
        case .focus(let number):
            let control = try Self.control(number, observation)
            guard !control.secure else { throw StepRefusal("#\(number) is a password field: the user types those") }
            try await controls.focus(number, in: observation)
            return "focused #\(number)"
        case .typeInto(let number, let text):
            return try await type(text, into: number, on: observation)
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
        case .calendar(let step):
            guard let calendar else { throw StepRefusal("the calendar can't be reached here") }
            return try await calendar.perform(step, say: say)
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

    /// The app keys go to, checked right before they're sent: never into a password field,
    /// and in Drive mode, where keys go to the app in front, only while that's the app worked in.
    func keys(_ observation: Sight) async throws -> Int32 {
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
    /// False when the control doesn't take a press; throws when it can't be found, or never
    /// confirmed the press.
    func press(_ number: Int, in observation: Sight) async throws -> Bool
    func focus(_ number: Int, in observation: Sight) async throws
    func set(_ number: Int, to text: String, in observation: Sight) async throws -> SetOutcome
    /// Selects all of the field's text; false when it can't.
    func selectAll(_ number: Int, in observation: Sight) async throws -> Bool
    /// Whether this exact field has focus and is still empty after taking focus.
    func readyForTyping(_ number: Int, in observation: Sight) async throws -> Bool
    /// Whether the field reads as `text` now.
    func holds(_ number: Int, _ text: String, in observation: Sight) async throws -> Bool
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
    private let calls: AccessibilityCalls

    public init() { self.init(calls: AccessibilityCalls()) }
    init(calls: AccessibilityCalls) { self.calls = calls }

    public func press(_ number: Int, in observation: Sight) async throws -> Bool {
        let element = try handle(number, observation)
        try GatedExecutor.stillWanted()
        let answer = calls.perform(element, kAXPressAction)
        switch Delivery(answer) {
        case .delivered: return true
        case .refused:
            if answer == .actionUnsupported { return false }
            throw StepRefusal("#\(number) didn't respond")
        case .uncertain:
            throw StepRefusal(
                "#\(number) never confirmed the press, so it may have happened: look before pressing it again",
                inputPosted: true)
        }
    }

    public func focus(_ number: Int, in observation: Sight) async throws {
        let element = try handle(number, observation)
        try GatedExecutor.stillWanted()
        switch Delivery(calls.set(element, kAXFocusedAttribute, kCFBooleanTrue)) {
        case .delivered: return
        case .refused: throw StepRefusal("#\(number) can't take focus")
        case .uncertain:
            guard try await Self.shows({ calls.focused(element) }) else {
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
        try GatedExecutor.stillWanted()
        let read = { calls.value(element, kAXValueAttribute) as? String }
        switch Delivery(calls.set(element, kAXValueAttribute, text as CFString)) {
        case .delivered:
            let kept = try await Self.settles(Self.trimmed(text)) { read().map(Self.trimmed) }
            return kept ? .kept : .unconfirmed
        case .refused: return .refused
        case .uncertain:
            // Spaces count: an edit to them alone may be what was lost.
            guard try await Self.shows({ read().map { $0 == text } }) else {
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

    public func holds(_ number: Int, _ text: String, in observation: Sight) async throws -> Bool {
        let element = try handle(number, observation)
        return try fieldValue(element, number: number).map(Self.trimmed) == Self.trimmed(text)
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
            if (read() ?? "") == wanted { return true }
            if attempt < tries { try await Task.sleep(for: every) }
        }
        return false
    }

    /// After an uncertain write: whether the app shows, within 300 ms, that it landed. A read it
    /// doesn't answer (nil) ends the wait: each can take the whole messaging timeout.
    private static func shows(_ landed: () -> Bool?) async throws -> Bool {
        let deadline = ContinuousClock.now + .milliseconds(300)
        while let answer = landed() {
            if answer { return true }
            guard ContinuousClock.now < deadline else { return false }
            try await Task.sleep(for: .milliseconds(10))
        }
        return false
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
            let selected = {
                calls.value(element, kAXSelectedTextRangeAttribute).flatMap { range in
                    count().map { CFEqual(range, value) && $0 == length }
                }
            }
            guard try await Self.shows(selected) else {
                throw StepRefusal(
                    "#\(number) never confirmed selecting its text: look before typing", inputPosted: true,
                    selectionOnly: true)
            }
            return true
        }
    }

    private func handle(_ number: Int, _ observation: Sight) throws -> AXUIElement {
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
        say: @escaping @Sendable (String) -> Void, show: @escaping @Sendable (Pointing) -> Void = { _ in },
        calendar: CalendarDesk? = nil, activity: @escaping @Sendable (Activity) -> Void = { _ in }
    ) -> GatedExecutor {
        let gate = SafetyGate(decisions: Decisions(model: decider), targets: MacTargets(topmost: !input.reachesBehind))
        return GatedExecutor(
            MacExecutor(
                input: input, opener: opener, say: say, show: show, calendar: calendar, activity: activity), gate: gate,
            confirm: confirm)
    }
}
