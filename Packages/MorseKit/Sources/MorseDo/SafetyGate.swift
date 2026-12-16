import CoreGraphics
import Foundation
import MorseContext
import MorseDecide

/// What the gate makes of a command just before it runs.
public enum GateVerdict: Sendable, Equatable {
    case go
    /// Sends, deletes, pays or the like: runs only after a countdown the user can stop.
    case confirm(Confirmation)
}

/// A step that waits on the countdown, as the pill names it.
public struct Confirmation: Sendable, Equatable {
    /// What it acts on, as the user would name it: "Send", "⌘↩ in Compose".
    public var target: String
    /// Who flagged it: "rules", or the decision model.
    public var source: String

    public init(target: String, source: String) {
        self.target = target
        self.source = source
    }
}

/// Reads what a command would act on, at the moment it would run.
public protocol TargetReader: Sendable {
    /// What a click at `point` (global points) lands on.
    func hit(at point: CGPoint) async -> ScreenReader.Hit?
    /// Where keys sent to the app with `pid` go.
    func focus(pid: Int32) async -> ScreenReader.Hit?
}

/// Accessibility on this Mac.
public struct MacTargets: TargetReader {
    public init() {}

    public func hit(at point: CGPoint) async -> ScreenReader.Hit? { ScreenReader.hit(at: point) }

    public func focus(pid: Int32) async -> ScreenReader.Hit? { ScreenReader.focus(pid: pid) }
}

/// Stands before the executor: asks whether a step could send, delete or pay, and if so has it
/// wait on a countdown. Morse's rules answer first; the decision model the user chose (if any)
/// is asked only when they're unsure, so it can only add a countdown, never remove one. Steps
/// that can't commit anything (looking, scrolling, typing without a return, opening) aren't
/// asked about at all, so they never wait on a model.
public struct SafetyGate: Sendable {
    public let decisions: Decisions
    public let targets: any TargetReader

    /// Weight on high and critical that makes a step risky even when its weighted level rounds
    /// lower: a model split between "none" and "critical" isn't averaged into "moderate".
    public static let splitRisk = 0.25

    public init(decisions: Decisions, targets: any TargetReader = MacTargets()) {
        self.decisions = decisions
        self.targets = targets
    }

    public func check(_ command: AgentCommand, on observation: Observation) async -> GateVerdict {
        guard let reach = await reach(command, on: observation) else { return .go }
        let context = DecisionContext(
            text: "The assistant is about to \(reach.step) in \(reach.facts.app.isEmpty ? "an app" : reach.facts.app)"
                + (reach.facts.window.isEmpty ? "." : ", window \"\(reach.facts.window)\"."),
            images: observation.frame.map { [DecisionImage(data: $0, type: "image/jpeg")] } ?? [],
            target: reach.facts)
        let answers = await decisions.decide([.risk], in: context)
        guard let answer = answers.first, Self.risky(answer) else { return .go }
        return .confirm(Confirmation(target: reach.name, source: answer.source))
    }

    /// High risk: the level rounds to high or above, or enough weight is on high and critical.
    /// An unanswered question (no model, a timeout, a refusal) isn't risky: the rules are the floor.
    public static func risky(_ answer: DecisionAnswer) -> Bool {
        guard case .score(_, let probabilities, _) = answer.value else { return false }
        if let level = answer.level, level >= DecisionQuestion.riskHigh { return true }
        guard probabilities.count == DecisionQuestion.risk.levels.count else { return false }
        return probabilities[DecisionQuestion.riskHigh...].reduce(0, +) >= splitRisk
    }

    /// What the step acts on, or nil for one that can't commit anything.
    struct Reach {
        var facts: ControlFacts
        /// For the pill: "Send".
        var name: String
        /// For the decision model: "press the button "Send"".
        var step: String
    }

    func reach(_ command: AgentCommand, on observation: Observation) async -> Reach? {
        let app = observation.app ?? ""
        switch command {
        case .click(let pixel, _, _), .double(let pixel), .drag(let pixel, _):
            guard let point = observation.geometry?.point(pixel) else { return nil }
            let hit = await targets.hit(at: point)
            let facts = ControlFacts(
                role: hit?.role ?? "", label: hit?.label ?? "", window: hit?.window ?? observation.window ?? "",
                app: app)
            let verb = command.verb == "drag" ? "drag from" : command.verb
            let what = hit.map { Self.describe($0.role, $0.label) } ?? "a point on screen"
            return Reach(facts: facts, name: hit?.label.nonEmpty ?? "this click", step: "\(verb) \(what)")
        case .pressControl(let number):
            guard let control = observation.control(number) else { return nil }
            let role = Self.accessibilityRole(control.role, secure: control.secure)
            let facts = ControlFacts(
                role: role, label: control.label ?? "", window: observation.window ?? "", app: app)
            return Reach(
                facts: facts, name: control.label ?? "#\(number)",
                step: "press " + Self.describe(role, control.label ?? ""))
        case .press(let chord):
            guard Self.commits(chord) else { return nil }
            return await keys(chord.written, observation)
        case .type(let text):
            guard text.contains(where: \.isNewline) else { return nil }
            return await keys("type text ending in return", observation)
        case .move, .scroll, .typeInto, .focus, .open, .wait, .say, .done:
            return nil
        }
    }

    private func keys(_ written: String, _ observation: Observation) async -> Reach {
        let focus = await observation.pid.asyncMap { await targets.focus(pid: $0) } ?? nil
        let facts = ControlFacts(
            role: focus?.role ?? "", label: focus?.label ?? "", window: focus?.window ?? observation.window ?? "",
            app: observation.app ?? "")
        let inside = focus.map { " with " + Self.describe($0.role, $0.label) + " focused" } ?? ""
        let name = facts.window.isEmpty ? written : "\(written) in \(facts.window)"
        return Reach(facts: facts, name: name, step: "press \(written)\(inside)")
    }

    /// Keys that can submit, confirm or delete: return, space (presses the focused button),
    /// delete, and shortcuts outside the everyday ones that only move around or edit.
    static func commits(_ chord: KeyChord) -> Bool {
        if chord.modifiers.isEmpty { return ["return", "space", "delete", "forwarddelete"].contains(chord.key) }
        return !everyday.contains(chord.written)
    }

    static let everyday: Set<String> = [
        "cmd+l", "cmd+t", "cmd+n", "cmd+f", "cmd+c", "cmd+v", "cmd+x", "cmd+a", "cmd+z", "cmd+shift+z", "cmd+[",
        "cmd+]", "cmd+w", "cmd+r", "cmd+=", "cmd+-", "cmd+0", "cmd+,", "cmd+tab", "cmd+shift+t", "cmd+up",
        "cmd+down", "cmd+left", "cmd+right", "ctrl+tab", "ctrl+shift+tab", "shift+tab", "cmd+1", "cmd+2", "cmd+3",
        "cmd+4", "cmd+5", "cmd+6", "cmd+7", "cmd+8", "cmd+9", "option+left", "option+right", "shift+left",
        "shift+right", "shift+up", "shift+down", "cmd+shift+left", "cmd+shift+right",
    ]

    /// `button "Send"`.
    static func describe(_ role: String, _ label: String) -> String {
        let kind = role.hasPrefix("AX") ? String(role.dropFirst(2)).lowercased() : role
        let name = label.isEmpty ? "" : " \"\(label)\""
        return (kind.isEmpty ? "an element" : "the \(kind)") + name
    }

    /// The Accessibility role behind `AppControls`' plain names, for the risk rules.
    static func accessibilityRole(_ name: String, secure: Bool) -> String {
        if secure { return "AXSecureTextField" }
        let roles: [String: String] = [
            "button": "AXButton", "link": "AXLink", "menu item": "AXMenuItem", "checkbox": "AXCheckBox",
            "switch": "AXCheckBox", "radio button": "AXRadioButton", "tab": "AXRadioButton",
            "pop-up button": "AXPopUpButton", "menu button": "AXMenuButton", "text field": "AXTextField",
            "text area": "AXTextArea", "search field": "AXTextField", "combo box": "AXComboBox",
        ]
        return roles[name] ?? name
    }
}

extension String {
    fileprivate var nonEmpty: String? { isEmpty ? nil : self }
}

extension Optional {
    fileprivate func asyncMap<T>(_ transform: (Wrapped) async -> T) async -> T? {
        guard let self else { return nil }
        return await transform(self)
    }
}

/// Runs each command only once the gate lets it: a risky one waits on `confirm`, the countdown.
/// Stopping the countdown stops the whole run.
public struct GatedExecutor: CommandExecutor {
    public let inner: any CommandExecutor
    public let gate: SafetyGate
    /// True when the countdown ran out, false when the user stopped it.
    public let confirm: @Sendable (Confirmation) async -> Bool

    public init(
        _ inner: any CommandExecutor, gate: SafetyGate, confirm: @escaping @Sendable (Confirmation) async -> Bool
    ) {
        self.inner = inner
        self.gate = gate
        self.confirm = confirm
    }

    public var isLive: Bool { inner.isLive }
    public var reachesBehind: Bool { inner.reachesBehind }

    public func prepare(_ observation: Observation) async {
        await inner.prepare(observation)
    }

    public func perform(_ command: AgentCommand, on observation: Observation) async throws -> String {
        if case .confirm(let confirmation) = await gate.check(command, on: observation) {
            guard await confirm(confirmation) else { throw AgentError.stopped }
            try Task.checkCancellation()
        }
        return try await inner.perform(command, on: observation)
    }
}
