import Foundation
import MorseContext

/// Carries out one command on the Mac, or describes it.
public protocol CommandExecutor: Sendable {
    /// Whether it posts input. The dry run doesn't.
    var isLive: Bool { get }
    /// Whether keys and typing reach the app being worked in even when another is in front.
    var reachesBehind: Bool { get }
    /// What the command did (or would do), for the person watching. Throws a `StepRefusal`
    /// for one that can't run against `observation`.
    func perform(_ command: AgentCommand, on observation: Sight) async throws -> String
    /// Called after each look, while the planner writes; it never delays the run.
    func prepare(_ observation: Sight) async
    /// The default browser, started or brought forward, for a `search`: keys go to its process.
    func browser() async throws -> Sight
}

extension CommandExecutor {
    public var reachesBehind: Bool { false }
    public func prepare(_ observation: Sight) async {}
    public func browser() async throws -> Sight { throw StepRefusal("there's no browser to search in here") }
}

/// Why a command didn't run.
public struct StepRefusal: Error, Sendable, Equatable, CustomStringConvertible {
    public let reason: String

    public init(_ reason: String) { self.reason = reason }

    public var description: String { reason }
}

/// Posts nothing: says what input each command would cause, in screen points and key codes.
public struct DryRunExecutor: CommandExecutor {
    public init() {}

    public var isLive: Bool { false }

    public func perform(_ command: AgentCommand, on observation: Sight) async throws -> String {
        switch command {
        case .move(let pixel):
            return try "would move the pointer to \(point(pixel, observation))"
        case .click(let pixel, let button, let count):
            let times = count == 1 ? "once" : count == 2 ? "twice" : "\(count) times"
            return try "would move the pointer to \(point(pixel, observation)) and click \(button.rawValue) \(times)"
        case .double(let pixel):
            return try "would move the pointer to \(point(pixel, observation)) and double-click left"
        case .drag(let from, let to):
            let start = try point(from, observation)
            return try "would press left at \(start), drag to \(point(to, observation)) and release"
        case .scroll(let pixel, let dx, let dy):
            return try "would scroll \(dy) lines down and \(dx) right at \(point(pixel, observation))"
        case .type(let text):
            return "would type \(text.count) characters as key events into the focused element"
        case .press(let chord):
            guard let code = KeyCodes.codes[chord.key] else { throw StepRefusal("there's no key named \(chord.key)") }
            let held = chord.modifiers.map(\.rawValue)
            let with = held.isEmpty ? "" : " with \(held.joined(separator: "+")) held"
            return "would press key code \(code) (\(chord.key))\(with)"
        case .pressControl(let number):
            return try "would AXPress \(control(number, observation))"
        case .typeInto(let number, let text):
            let target = try control(number, observation, typing: true)
            return "would set the value of \(target) to \(text.count) characters"
        case .focus(let number):
            return try "would focus \(control(number, observation))"
        case .open(.app(let name)):
            return "would open the app named \(PlannerPrompt.quoted(name)), or bring it forward"
        case .open(.web(let url)):
            return "would open \(url.absoluteString) in the default browser"
        case .open(.mail(let url)):
            return "would start a draft in the default mail app (\(url.scheme ?? "mailto"):…)"
        case .search(let words):
            return "would press cmd+t in the default browser, type \(words.count) characters and press return"
        case .wait(let ms):
            return "would wait \(ms) ms"
        case .say(let text):
            return "would show: \(text)"
        case .done(let summary):
            return summary.map { "finished: \($0)" } ?? "finished"
        }
    }

    private func point(_ pixel: PixelPoint, _ observation: Sight) throws -> String {
        guard let geometry = observation.geometry else { throw StepRefusal("no picture this turn, so no pixels") }
        guard let point = geometry.point(pixel) else { throw StepRefusal("that point is outside the picture") }
        return "(\(Self.number(point.x)), \(Self.number(point.y))) pt"
    }

    private func control(_ number: Int, _ observation: Sight, typing: Bool = false) throws -> String {
        guard let control = observation.control(number) else { throw StepRefusal("there's no control #\(number)") }
        if typing, control.secure { throw StepRefusal("#\(number) is a password field") }
        var text = "#\(number) (\(control.role)"
        if let label = control.label { text += " " + PlannerPrompt.quoted(label) }
        let middle = CGPoint(x: control.frame.midX, y: control.frame.midY)
        return text + " at (\(Self.number(middle.x)), \(Self.number(middle.y))) pt)"
    }

    /// Whole points as integers, others to one decimal.
    static func number(_ value: CGFloat) -> String {
        value == value.rounded() ? String(Int(value)) : String(format: "%.1f", Double(value))
    }
}
