import ApplicationServices
import Foundation
import MorseContext

/// Carries each command out on this Mac: pointer and keys through `input` (Background or
/// Drive), `#N` through Accessibility on the very control the planner was told about, and
/// `open` through `Opener`. Every refusal says why, so the planner can try another way.
public struct MacExecutor: CommandExecutor {
    public let input: any InputDriver
    public let opener: Opener
    public let controls: any ControlActing
    /// Shows a `say` line to the user.
    public let say: @Sendable (String) -> Void

    public init(
        input: any InputDriver, opener: Opener = Opener(), controls: any ControlActing = AccessibilityControls(),
        say: @escaping @Sendable (String) -> Void
    ) {
        self.input = input
        self.opener = opener
        self.controls = controls
        self.say = say
    }

    public var isLive: Bool { true }
    public var reachesBehind: Bool { input.reachesBehind }

    public func prepare(_ observation: Observation) async {
        await input.prepare(pid: observation.pid)
    }

    public func perform(_ command: AgentCommand, on observation: Observation) async throws -> String {
        switch command {
        case .move(let pixel):
            let point = try Self.point(pixel, observation)
            try await input.move(to: point)
            return "moved the pointer to \(Self.written(point))"
        case .click(let pixel, let button, let count):
            let point = try Self.point(pixel, observation)
            try await input.click(at: point, button: button, count: count)
            return "clicked \(button.rawValue) at \(Self.written(point))" + (count > 1 ? " ×\(count)" : "")
        case .double(let pixel):
            let point = try Self.point(pixel, observation)
            try await input.click(at: point, button: .left, count: 2)
            return "double-clicked at \(Self.written(point))"
        case .drag(let from, let to):
            let start = try Self.point(from, observation)
            let end = try Self.point(to, observation)
            try await input.drag(from: start, to: end)
            return "dragged from \(Self.written(start)) to \(Self.written(end))"
        case .scroll(let pixel, let dx, let dy):
            let point = try Self.point(pixel, observation)
            try await input.scroll(at: point, dx: dx, dy: dy)
            return "scrolled \(dy) down, \(dx) right at \(Self.written(point))"
        case .type(let text):
            try await input.type(text, pid: observation.pid)
            return "typed \(text.count) characters"
        case .press(let chord):
            try await input.press(chord, pid: observation.pid)
            return "pressed \(chord.written)"
        case .pressControl(let number):
            let control = try Self.control(number, observation)
            if try await controls.press(number, in: observation) {
                return "pressed #\(number)"
            }
            // Some controls (many web links) don't take AXPress: click their middle instead.
            try await input.click(at: CGPoint(x: control.frame.midX, y: control.frame.midY), button: .left, count: 1)
            return "clicked #\(number)"
        case .focus(let number):
            _ = try Self.control(number, observation)
            try await controls.focus(number, in: observation)
            return "focused #\(number)"
        case .typeInto(let number, let text):
            let control = try Self.control(number, observation)
            guard !control.secure else { throw StepRefusal("#\(number) is a password field: the user types those") }
            // A field already holding text is set whole; an empty one is typed into, so web
            // pages see real key events.
            if let value = control.value, !value.isEmpty,
                try await controls.set(number, to: text, in: observation)
            {
                return "set #\(number) to \(text.count) characters"
            }
            try await controls.focus(number, in: observation)
            if let value = control.value, !value.isEmpty {
                try await input.press(KeyChord([.command], "a"), pid: observation.pid)
            }
            try await input.type(text, pid: observation.pid)
            return "typed \(text.count) characters into #\(number)"
        case .open(let target):
            return try await opener.open(target)
        case .wait(let ms):
            try await Task.sleep(for: .milliseconds(ms))
            return "waited \(ms) ms"
        case .say(let text):
            say(text)
            return "said it"
        case .done(let summary):
            if let summary { say(summary) }
            return "finished"
        }
    }

    static func point(_ pixel: PixelPoint, _ observation: Observation) throws -> CGPoint {
        guard let geometry = observation.geometry else { throw StepRefusal("no picture this turn, so no pixels") }
        guard let point = geometry.point(pixel) else { throw StepRefusal("that point is outside the picture") }
        return point
    }

    static func control(_ number: Int, _ observation: Observation) throws -> AppControl {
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
    func press(_ number: Int, in observation: Observation) async throws -> Bool
    func focus(_ number: Int, in observation: Observation) async throws
    /// False when the field doesn't take a value, or didn't keep it.
    func set(_ number: Int, to text: String, in observation: Observation) async throws -> Bool
}

/// Through Accessibility, on the handle read with the controls: never a control found again
/// by number, which could be another one by now. One that moved since is refused.
public struct AccessibilityControls: ControlActing {
    public init() {}

    public func press(_ number: Int, in observation: Observation) async throws -> Bool {
        let element = try handle(number, observation)
        let result = AXUIElementPerformAction(element, kAXPressAction as CFString)
        if result == .actionUnsupported { return false }
        guard result == .success else { throw StepRefusal("#\(number) didn't respond") }
        return true
    }

    public func focus(_ number: Int, in observation: Observation) async throws {
        let element = try handle(number, observation)
        guard AXUIElementSetAttributeValue(element, kAXFocusedAttribute as CFString, kCFBooleanTrue) == .success
        else { throw StepRefusal("#\(number) can't take focus") }
    }

    public func set(_ number: Int, to text: String, in observation: Observation) async throws -> Bool {
        let element = try handle(number, observation)
        guard AXUIElementSetAttributeValue(element, kAXValueAttribute as CFString, text as CFString) == .success
        else { return false }
        return ScreenReader.string(element, kAXValueAttribute) == text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func handle(_ number: Int, _ observation: Observation) throws -> AXUIElement {
        guard let control = observation.control(number), let element = observation.handles?.element(number) else {
            throw StepRefusal("there's no control #\(number)")
        }
        guard let frame = ScreenReader.frame(of: element), Self.same(frame, control.frame) else {
            throw StepRefusal("#\(number) moved or closed since the picture: look again")
        }
        return element
    }

    static func same(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.minX - b.minX) <= 2 && abs(a.minY - b.minY) <= 2 && abs(a.width - b.width) <= 2
            && abs(a.height - b.height) <= 2
    }
}
