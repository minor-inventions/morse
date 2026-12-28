import Foundation
import MorseContext

/// Carries out one command on the Mac, or describes it.
public protocol CommandExecutor: Sendable {
    /// Whether it posts input. The dry run doesn't.
    var isLive: Bool { get }
    /// Whether keys and typing reach the app being worked in even when another is in front.
    var reachesBehind: Bool { get }
    /// Whether it runs a question: it may get about to find the answer, and change nothing.
    var answersOnly: Bool { get }
    /// What the command did (or would do), for the person watching. Throws a `StepRefusal`
    /// for one that can't run against `observation`.
    func perform(_ command: AgentCommand, on observation: Sight) async throws -> String
    /// True only if a successful perform checks the resulting state locally.
    func verifies(_ command: AgentCommand, on observation: Sight) -> Bool
    /// A fresh, exact read of the original field. A missing AX value proves nothing.
    func emptyField(_ number: Int, on observation: Sight) async throws -> Bool
    /// Whether the user can see control `number`: nothing is over it. False when that can't be told.
    func shows(_ number: Int, on observation: Sight) async throws -> Bool
    /// Called after each look, while the planner writes; it never delays the run.
    func prepare(_ observation: Sight) async
    /// The Mac's calendars, when `calendar` lines reach them.
    var calendar: CalendarDesk? { get }
    /// Whether `gmail` lines open Gmail in the browser, and when the planner should use them.
    var gmail: GmailUse? { get }
    /// Returns once the countdown for `confirmation` ran out; throws when the user stopped it.
    func countdown(_ confirmation: Confirmation) async throws
}

extension CommandExecutor {
    public var reachesBehind: Bool { false }
    public var answersOnly: Bool { false }
    public func verifies(_ command: AgentCommand, on observation: Sight) -> Bool { false }
    public func emptyField(_ number: Int, on observation: Sight) async throws -> Bool { false }
    public func shows(_ number: Int, on observation: Sight) async throws -> Bool { false }
    public func prepare(_ observation: Sight) async {}
    public var calendar: CalendarDesk? { nil }
    public var gmail: GmailUse? { nil }
    /// With no countdown to show, what needs one doesn't happen.
    public func countdown(_ confirmation: Confirmation) async throws { throw AgentError.stopped }
}

/// Why a step could not be completed. Some input may have landed before verification failed.
public struct StepRefusal: Error, Sendable, Equatable, CustomStringConvertible {
    public let reason: String

    package let inputPosted: Bool
    /// What was posted only moved the focus or selection: no text can have landed.
    package let selectionOnly: Bool

    public init(_ reason: String) {
        self.init(reason, inputPosted: false)
    }

    package init(_ reason: String, inputPosted: Bool, selectionOnly: Bool = false) {
        self.reason = reason
        self.inputPosted = inputPosted
        self.selectionOnly = selectionOnly
    }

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
        case .choose(let number, let option):
            return try "would choose \(PlannerPrompt.quoted(option)) in \(control(number, observation))"
        case .open(.app(let name)):
            return "would open the app named \(PlannerPrompt.quoted(name)), or bring it forward"
        case .open(.web(let url)):
            return "would open \(url.absoluteString) in the default browser"
        case .open(.mail(let url)):
            return "would start a draft in the default mail app (\(url.scheme ?? "mailto"):…)"
        case .open(.gmail(let link)):
            return "would open \(link.url.absoluteString) in the default browser"
        case .wait(let ms):
            return "would wait \(ms) ms"
        case .say(let text):
            return "would show: \(text)"
        case .show(let mark):
            let rect = try Pointing.find(mark, on: observation).rect
            let place = [rect.minX, rect.minY].map { Self.number($0) }.joined(separator: ", ")
            return "would \(mark.kind.rawValue) (\(place), \(Self.number(rect.width))×\(Self.number(rect.height))) pt"
        case .ask(let question, let choices):
            return "would ask: \(question)" + (choices.isEmpty ? "" : " (choices: \(choices.joined(separator: ", ")))")
        case .done(let summary):
            return summary.map { "finished: \($0)" } ?? "finished"
        case .calendar(.find(let range, _)):
            return "would read the Mac's calendars for \(range)"
        case .calendar(.add(_, let start, let length)):
            return "would add an event at \(start)" + (length.map { " for \($0)" } ?? "")
        case .calendar(.move(let event, let start, _)):
            return "would move E\(event) to \(start)"
        case .calendar(.show(let event)):
            return "would open E\(event) in Calendar"
        case .volume(let step):
            switch step {
            case .mute(let on): return on ? "would mute the sound" : "would unmute the sound"
            case .by(let change): return "would change the volume by \(change)"
            case .to(let level): return "would set the volume to \(level)"
            }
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
