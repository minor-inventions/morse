import AppKit
import Foundation
import MorseContext
import MorseDecide

/// Carries each command out on this Mac: pointer and keys through `input` (Background or
/// Drive), `#N` through Accessibility on the very control the planner was told about, and
/// `open` through `Opener`. Every refusal says why, so the planner can try another way.
/// Right before input it checks where it lands: never a password manager's or Morse's window,
/// never keys into a password field, and in Drive mode keys only while the app is in front.
/// While macOS shows a prompt of its own, it sends nothing, and one that stays ends the run.
public struct MacExecutor: CommandExecutor {
    public let input: any InputDriver
    var browserObserver: any Observer = MacObserver()
    public let opener: Opener
    public let controls: any ControlActing
    public let windows: any WindowFinder
    public let targets: any TargetReader
    /// The app in front, where Drive mode's keys go.
    public let front: @Sendable () async -> Int32?
    /// Whether macOS is showing a password or permission prompt.
    public let prompted: @Sendable () -> Bool
    /// Waits a fifth of a second between looks at a prompt.
    let pause: @Sendable () async throws -> Void
    /// Shows a `say` line to the user.
    public let say: @Sendable (String) -> Void
    /// Draws a guide mark on screen.
    public let show: @Sendable (Pointing) -> Void
    /// The Mac's calendars, for `calendar` lines.
    public let calendar: CalendarDesk?
    public let gmail: GmailUse?
    let sound: any SoundOutput
    /// Told what each step is about to do, just before it does it: the companion cursor.
    /// Called without waiting, so a step is never held up for a drawing.
    public let activity: @Sendable (Activity) -> Void

    public init(
        input: any InputDriver, opener: Opener = Opener(), controls: any ControlActing = AccessibilityControls(),
        windows: any WindowFinder = MacWindows(), targets: any TargetReader = MacTargets(),
        front: @escaping @Sendable () async -> Int32? = {
            await MainActor.run { NSWorkspace.shared.frontmostApplication?.processIdentifier }
        },
        prompted: @escaping @Sendable () -> Bool = { SystemPrompt.isShowing() },
        pause: @escaping @Sendable () async throws -> Void = { try await Task.sleep(for: .milliseconds(200)) },
        say: @escaping @Sendable (String) -> Void, show: @escaping @Sendable (Pointing) -> Void = { _ in },
        calendar: CalendarDesk? = nil, gmail: GmailUse? = nil, sound: any SoundOutput = MacSound(),
        activity: @escaping @Sendable (Activity) -> Void = { _ in }
    ) {
        self.sound = sound
        self.calendar = calendar
        self.gmail = gmail
        self.show = show
        self.activity = activity
        self.input = input
        self.opener = opener
        self.controls = controls
        self.windows = windows
        self.targets = targets
        self.front = front
        self.prompted = prompted
        self.pause = pause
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

    public func emptyField(_ number: Int, on observation: Sight) async throws -> Bool {
        try await controls.holds(number, "", in: observation)
    }

    public func shows(_ number: Int, on observation: Sight) async throws -> Bool {
        guard let control = observation.control(number) else { return false }
        let middle = CGPoint(x: control.frame.midX, y: control.frame.midY)
        guard let window = window(at: middle), window.pid == observation.pid, !window.isPrivate else { return false }
        if DirectEdit.observer != nil {
            guard window.bounds == observation.windowFrame, try await controls.isOnTop(number, in: observation)
            else { return false }
            // Morse draws a click-through overlay during a run. Only accept our
            // own verified pass-through panel after the system-wide AX hit test.
            guard let top = windows.topmost(at: middle) else { return false }
            if top != window {
                guard top.pid == getpid(), await windows.passesInput(top) else { return false }
            }
            return await front() == window.pid && windows.window(at: middle) == window
                && windows.topmost(at: middle) == top
        }
        guard case .local(let request, let observer) = NamedPress.pressing else {
            return try await controls.isOnTop(number, in: observation)
        }
        try await observer.check()
        guard await front() == window.pid, windows.topmost(at: middle) == window,
            window.bounds == observation.windowFrame, let original = observation.handles?.element(number),
            try await controls.isOnTop(number, in: observation)
        else { return false }
        // A new composer or Send control can change the gate's decision about the same button.
        let fresh = try await observer.observeControls()
        guard fresh.pid == window.pid, fresh.windowFrame == observation.windowFrame,
            fresh.app == observation.app, fresh.window == observation.window,
            fresh.controls == observation.controls, NamedPress.control(request, on: fresh) == control,
            let current = fresh.handles?.element(number), CFEqual(original, current)
        else { return false }
        try await observer.check()
        return await front() == window.pid && windows.topmost(at: middle) == window
    }

    public func prepare(_ observation: Sight) async {
        await input.prepare(pid: observation.pid)
    }

    public func perform(_ command: AgentCommand, on observation: Sight) async throws -> String {
        if command.acts { try await checkPrompt() }
        if let menu = observation.menuCommand, case .pressControl(let number) = command {
            guard observation.controls.last?.number == number, let pid = observation.pid,
                pid != getpid(), await front() == pid, await targets.focus(pid: pid)?.role != kAXSecureTextFieldSubrole
            else { throw StepRefusal("The front window changed.") }
            return try menu.press(pid: pid, sight: observation, prompted: prompted)
        }
        let shown = Activity.of(command, on: observation)
        // Never announce a click that fails validation. Drag samples follow the
        // real pointer from its starting point instead of jumping to the drop.
        if var step = shown, step.kind != .click {
            if !input.reachesBehind, case .drag(let from, _) = command {
                step.point = try Self.point(from, observation)
            }
            activity(step)
        }
        let result = try await execute(command, on: observation)
        if let shown, shown.kind == .click { activity(shown) }
        return result
    }

    private func execute(_ command: AgentCommand, on observation: Sight) async throws -> String {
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
            let pid = try await keys(observation)
            if let target = observation.browser {
                let fresh = try await browserObserver.observeBrowser()
                guard fresh.browser == target, fresh.pid == pid else {
                    throw StepRefusal("the browser or its focus changed")
                }
                try GatedExecutor.stillWanted()
            }
            try await input.press(chord, pid: pid)
            return "pressed \(chord.written)"
        case .pressControl(let number):
            let control = try Self.control(number, observation)
            if control.role == "checkbox" {
                guard !control.secure, let value = control.value, ["0", "1"].contains(value),
                    try controls.checkbox(number, in: observation) == (value == "1")
                else { throw StepRefusal("Check the checkbox state before pressing it.") }
                // A click could hit a different control. Require the original AX action.
                guard try await controls.press(number, in: observation) else {
                    throw StepRefusal("This checkbox doesn't support a direct press.")
                }
                try await ControlEffect.verify(number) {
                    try controls.checkbox(number, in: observation).map { $0 == (value == "0") }
                }
                return "pressed #\(number)"
            }
            if try await controls.press(number, in: observation) {
                // Its menu isn't on the planner's list: closed again, with its options told instead.
                if input.reachesBehind, AccessibilityControls.opensMenu(control),
                    let options = try await controls.options(number, in: observation)
                {
                    throw StepRefusal(
                        "#\(number) opens a menu: pick from it with choose #\(number) \"option\". "
                            + AccessibilityControls.offer(options))
                }
                return "pressed #\(number)"
            }
            guard !NamedPress.local else { throw StepRefusal("That control doesn’t support a press") }
            // Some controls (many web links) don't take AXPress: click their middle instead,
            // when that's where the app's own window is, not one covering it.
            // The gate judged this control, so the click may land on no other.
            guard try await !controls.covered(number, in: observation) else {
                throw StepRefusal("#\(number) doesn't take a press, and something else covers it: look again")
            }
            let middle = CGPoint(x: control.frame.midX, y: control.frame.midY)
            // Last, since another app can come forward meanwhile.
            guard let window = window(at: middle), window.pid == observation.pid, !window.isPrivate else {
                throw StepRefusal("#\(number) doesn't take a press, and another window covers it")
            }
            try await checkPrompt()
            try GatedExecutor.stillWanted()
            try await input.click(at: middle, button: .left, count: 1)
            return "clicked #\(number)"
        case .focus(let number):
            let control = try Self.control(number, observation)
            guard !control.secure else { throw StepRefusal("#\(number) is a password field: the user types those") }
            try await controls.focus(number, in: observation)
            return "focused #\(number)"
        case .choose(let number, let option):
            try await controls.choose(number, option, in: observation)
            return "chose from #\(number)"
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
            if case .control(let number) = mark.target {
                // The planner may have taken seconds. covered also rechecks the original
                // Accessibility handle, its frame and its label before the hit test.
                guard let pid = observation.pid, try await !controls.covered(number, in: observation),
                    await front() == pid
                else { throw StepRefusal("the control is no longer in front: look again") }
                try GatedExecutor.stillWanted()
            }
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
        case .volume(let step): return try step.perform(on: sound)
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
        try await checkPrompt()
        return pid
    }

    /// Ends the run when a prompt is still up after about 5 seconds. One that went by itself (an app
    /// being verified) or was answered leaves a new screen to look at. A step's own first input (a
    /// press, taking focus) can bring one up, so it's checked again before the next.
    func checkPrompt() async throws {
        guard prompted() else { return }
        for _ in 0..<25 {
            try await pause()
            try GatedExecutor.stillWanted()
            if !prompted() { throw StepRefusal("a macOS prompt was in the way and has gone: look again") }
        }
        throw AgentError.systemPrompt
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

extension GatedExecutor {
    public func emptyField(_ number: Int, on observation: Sight) async throws -> Bool {
        try await inner.emptyField(number, on: observation)
    }

    public func verifies(_ command: AgentCommand, on observation: Sight) -> Bool {
        inner.verifies(command, on: observation)
    }

    /// Carries out steps on this Mac with `input`, behind the safety gate. Drive's real input,
    /// which doesn't reach behind other windows, is checked against what's on top there.
    public static func onMac(
        input: any InputDriver, decider: (any Decider)?, opener: Opener = Opener(),
        confirm: @escaping @Sendable (Confirmation) async -> Bool,
        say: @escaping @Sendable (String) -> Void, show: @escaping @Sendable (Pointing) -> Void = { _ in },
        calendar: CalendarDesk? = nil, gmail: GmailUse? = nil,
        activity: @escaping @Sendable (Activity) -> Void = { _ in }
    ) -> GatedExecutor {
        let gate = SafetyGate(decisions: Decisions(model: decider), targets: MacTargets(topmost: !input.reachesBehind))
        return GatedExecutor(
            MacExecutor(
                input: input, opener: opener, say: say, show: show, calendar: calendar, gmail: gmail, activity: activity
            ),
            gate: gate,
            confirm: confirm)
    }
}
