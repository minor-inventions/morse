import AppKit
import CoreGraphics
import Foundation
import MorseContext
import MorseDecide

/// What the gate makes of a command just before it runs.
public enum GateVerdict: Sendable, Equatable {
    case go
    /// Cannot be handled by a timed confirmation.
    case review
    /// Other risky actions wait on the normal countdown.
    case confirm(Confirmation)
    /// Never runs, and why: a question's step that would change something.
    case refuse(String)
}

/// A step that waits for the user.
public struct Confirmation: Sendable, Equatable {
    /// What it acts on, as the user would name it: "Send", "⌘↩ in Compose".
    public var target: String
    /// Who flagged it: "rules", or the decision model.
    public var source: String
    /// Where it is on screen (global points, top left), when known: the countdown shows there too.
    public var place: CGRect?
    /// What the button authorizes. Never carry the text being typed.
    public enum Action: Sendable, Equatable {
        case named, press, click
        case type(Keys), typeInto(Keys), replace(Keys)
    }
    public enum Keys: Sendable {
        case plain, returnKey, tabSpace, tabReturn
        init(returns: Bool, tabs: Bool) {
            self = tabs ? (returns ? .tabReturn : .tabSpace) : (returns ? .returnKey : .plain)
        }
    }
    public var action: Action

    /// The app the gate found at the target, for display only.
    public var app: String
    public internal(set) var review: SendReview?

    public init(target: String, source: String, place: CGRect? = nil, action: Action = .named, app: String = "") {
        self.target = target
        self.source = source
        self.place = place
        self.action = action
        self.app = app
    }

    /// The same step, flagged the same way. The app name and position are for display only.
    public static func == (a: Self, b: Self) -> Bool {
        a.target == b.target && a.source == b.source && a.action == b.action && a.review == b.review
    }
}

/// Reads what a command would act on, at the moment it would run.
public protocol TargetReader: Sendable {
    /// What a click at `point` (global points) lands on: an element of the window that gets
    /// the click there, never of one Morse leaves out (its own, a password manager's).
    func hit(at point: CGPoint) async -> ScreenReader.Hit?
    /// Where keys sent to the app with `pid` go.
    func focus(pid: Int32) async -> ScreenReader.Hit?
    /// The text in the field that has focus in the app with `pid`, or nil when it can't be read
    /// (or is a password field, never read).
    func text(pid: Int32) async -> String?
    /// Whether all of the text in the multi-line field that has focus is selected, so typing
    /// replaces it.
    func replacing(pid: Int32) async -> Bool
}

extension TargetReader {
    public func text(pid: Int32) async -> String? { nil }
    public func replacing(pid: Int32) async -> Bool { false }
}

/// Accessibility on this Mac, through the same window list input uses.
public struct MacTargets: TargetReader {
    let windows: any WindowFinder
    /// Drive mode: real input lands on whatever is on top (a menu, the Dock), not only on
    /// ordinary windows.
    let topmost: Bool

    public init(windows: any WindowFinder = MacWindows(), topmost: Bool = false) {
        self.windows = windows
        self.topmost = topmost
    }

    public func hit(at point: CGPoint) async -> ScreenReader.Hit? {
        let window = topmost ? windows.topmost(at: point) : windows.window(at: point)
        guard let window, !window.isPrivate else { return nil }
        return ScreenReader.hit(at: point, pid: window.pid)
    }

    public func focus(pid: Int32) async -> ScreenReader.Hit? { ScreenReader.focus(pid: pid) }

    public func text(pid: Int32) async -> String? { ScreenReader.focusedText(pid: pid) }

    public func replacing(pid: Int32) async -> Bool { ScreenReader.focusSelectsAll(pid: pid) }
}

/// Stands before the executor: asks whether a step could send, delete or pay, and if so has it
/// wait on a review or countdown. Morse's rules answer first; the decision model the user chose (if any)
/// is asked only when they're unsure, so it can only add a countdown, never remove one, and
/// when it's asked and gives no answer (a timeout, a refusal, an error) the step waits on the
/// countdown too. With no decision model chosen, a click or press on a control the rules can
/// read and don't flag goes ahead; anything else that could commit (keys, a typed return, a
/// point Accessibility can't read) counts down, since only a model could judge it. Steps that
/// can't commit anything (looking, scrolling, opening, a click into a text field, typing into
/// one without a return, a Return in a search field) aren't asked about at all, so they never
/// wait on a model or a countdown.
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

    public func check(_ command: AgentCommand, on observation: Sight) async -> GateVerdict {
        guard let reach = await reach(command, on: observation) else { return .go }
        let confirm = { (source: String) in
            GateVerdict.confirm(
                Confirmation(
                    target: reach.name, source: source, place: reach.place, action: reach.action,
                    app: reach.unknownPoint ? "" : reach.facts.app))
        }
        if Self.delivery(command, reach: reach, on: observation) { return .review }
        if reach.always { return confirm("rules") }
        let context = DecisionContext(
            text: "The assistant is about to \(reach.step) in \(reach.facts.app.isEmpty ? "an app" : reach.facts.app)"
                + (reach.facts.window.isEmpty ? "." : ", window \"\(reach.facts.window)\"."),
            images: observation.frame.map { [DecisionImage(data: $0, type: "image/jpeg")] } ?? [],
            target: reach.facts)
        guard let answer = await decisions.decide([.risk], in: context).first else { return .go }
        if answer.value == .unanswered(.noModel), !reach.judged {
            return confirm("rules, with no decision model to ask")
        }
        switch Self.reading(answer) {
        case .safe: return .go
        case .risky: return confirm(answer.source)
        case .unanswered:
            let model = answer.source.isEmpty ? "the decision model" : answer.source
            return confirm("\(model), which didn't answer")
        }
    }

    enum Reading { case safe, risky, unanswered }

    /// Risky: the level rounds to high or above, or enough weight is on high and critical.
    /// Unanswered: a model was asked and gave nothing usable. With no model chosen, an unsure
    /// rule is safe: the rules are the floor.
    static func reading(_ answer: DecisionAnswer) -> Reading {
        switch answer.value {
        case .score(_, let probabilities, _):
            if let level = answer.level, level >= DecisionQuestion.riskHigh { return .risky }
            // The rules' answer has no weights: its level decides. A model's always has them.
            guard probabilities.count == DecisionQuestion.risk.levels.count else { return .safe }
            return probabilities[DecisionQuestion.riskHigh...].reduce(0, +) >= splitRisk ? .risky : .safe
        case .unanswered(.noModel), .unsure: return .safe
        case .refused, .unanswered, .predicate, .choice: return .unanswered
        }
    }

    /// What the step acts on, or nil for one that can't commit anything.
    struct Reach {
        var facts: ControlFacts
        /// For the pill: "Send".
        var name: String
        var action: Confirmation.Action = .named
        /// For the decision model: "press the button "Send"".
        var step: String
        /// Waits on the countdown without asking: what it reaches can't be read in time.
        var always = false
        /// The rules can clear it alone: a control with a name they read. Keys, typing and
        /// unnamed or unreadable targets need a model to go ahead without a countdown.
        var judged = true
        /// Where it is, for the countdown on screen: nil for keys, which land wherever focus is.
        var place: CGRect?
        /// Without a hit, the observation's app may not own this point.
        var unknownPoint = false
    }

    /// A spot the size of a fingertip around `point`.
    static func spot(_ point: CGPoint) -> CGRect {
        CGRect(x: point.x - 16, y: point.y - 16, width: 32, height: 32)
    }

    func reach(_ command: AgentCommand, on observation: Sight) async -> Reach? {
        switch command {
        case .click(let pixel, _, _), .double(let pixel):
            guard let point = observation.geometry?.point(pixel) else { return nil }
            let hit = await targets.hit(at: point)
            // Into a text field: it only takes focus (a password field reads as secure, not text).
            if Self.editable(hit) { return nil }
            let what = hit.map { Self.describe($0.role, $0.label) } ?? "a point on screen"
            let label = Self.label(hit)
            return Reach(
                facts: facts(hit, observation), name: label ?? "this click", action: label == nil ? .click : .named,
                step: "\(command.verb) \(what)", judged: label != nil, place: Self.spot(point), unknownPoint: hit == nil
            )
        case .drag(let from, let to):
            // Where it's dropped decides what a drag does: onto the Trash, into a folder.
            guard let start = observation.geometry?.point(from), let end = observation.geometry?.point(to) else {
                return nil
            }
            let source = await targets.hit(at: start)
            let target = await targets.hit(at: end)
            let what = source.map { Self.describe($0.role, $0.label) } ?? "a point on screen"
            let onto = target.map { Self.describe($0.role, $0.label) } ?? "another point"
            return Reach(
                facts: facts(target, observation), name: "drop onto " + (Self.label(target) ?? "this point"),
                step: "drag \(what) onto \(onto)", judged: Self.label(target) != nil, place: Self.spot(end),
                unknownPoint: target == nil)
        case .pressControl(let number):
            guard let control = observation.control(number) else { return nil }
            return Self.control(control, number, observation, step: "press")
        case .choose(let number, let option):
            guard let control = observation.control(number) else { return nil }
            let opener = Self.control(control, number, observation, step: "press")
            guard AccessibilityControls.opensMenu(control) else { return opener }
            // The option is what it does: "Delete" in a menu named "Actions". A page can also give "Send" a menu.
            let facts = ControlFacts(
                role: kAXMenuItemRole, label: option, window: observation.window ?? "", app: observation.app ?? "")
            let risky = Self.sends(opener.name) || RiskRules.level(opener.facts) != nil
            return Reach(
                facts: facts, name: risky ? "\(opener.name): \(option)" : option,
                step: "choose \(Self.describe(facts.role, option))", always: risky, place: control.frame)
        case .typeInto(let number, let text):
            guard let control = observation.control(number) else { return nil }
            let tabs = Self.tabsAway(text)
            // `type #N` sets a field whole: in a multi-line field holding text, the user's draft
            // would be gone. A single-line field is replaced as asked.
            let replaces = Self.replaces(control)
            let returns = text.contains(where: \.isNewline) && !Self.valueOnly(control, text: text)
            let searching =
                returns && !text.dropLast().contains(where: \.isNewline)
                && Self.searches(AppControls.role(named: control.role), control.label ?? "")
            guard (returns && !searching) || tabs || replaces else { return nil }
            let step =
                replaces
                ? "replace the text\(returns ? ", typing text ending in return," : "") in"
                : "type text ending in return into"
            var reach = Self.control(control, number, observation, step: step)
            let keys = Confirmation.Keys(returns: returns, tabs: tabs)
            reach.action = replaces ? .replace(keys) : .typeInto(keys)
            reach.always = tabs
            reach.judged = false
            return reach
        case .press(let chord):
            // Outside a text field a plain letter is a shortcut: archive, delete, report.
            let focus = await focus(observation)
            let letter = chord.modifiers.isEmpty && chord.key.count == 1
            if letter && Self.editable(focus) {
                return await typing(chord.key, at: focus, observation)
            }
            let search = chord.modifiers.isEmpty && chord.key == "return" && Self.searches(focus)
            guard (Self.commits(chord) && !search) || letter else { return nil }
            var reach = keys("press \(chord.written)", at: focus, observation)
            reach.action = .press
            return reach
        case .type(let text):
            return await typing(text, at: focus(observation), observation)
        case .move, .scroll, .focus, .open, .wait, .say, .show, .ask, .done, .calendar, .volume:
            return nil
        }
    }

    private func typing(_ text: String, at focus: ScreenReader.Hit?, _ observation: Sight) async -> Reach? {
        let returns = text.contains(where: \.isNewline)
        // After select-all in a draft, typing replaces the whole draft.
        var replaces = false
        if Self.editable(focus), let pid = observation.pid { replaces = await targets.replacing(pid: pid) }
        let tabs = Self.tabsAway(text)
        let sends = returns && (!Self.searches(focus) || text.dropLast().contains(where: \.isNewline))
        guard sends || tabs || !Self.editable(focus) || replaces else { return nil }
        let typing = returns ? "type text ending in return" : "type keys"
        var reach = keys(replaces ? "replace all the selected text: " + typing : typing, at: focus, observation)
        let keys = Confirmation.Keys(returns: returns, tabs: tabs)
        reach.action = replaces ? .replace(keys) : .type(keys)
        if replaces {
            reach.name = focus.map { $0.label.isEmpty ? $0.window : $0.label } ?? reach.name
        }
        reach.always = tabs
        return reach
    }

    /// What the rules and the model read about `hit`, named after the app whose window it's in.
    private func facts(_ hit: ScreenReader.Hit?, _ observation: Sight) -> ControlFacts {
        guard let hit else { return ControlFacts(role: "", label: "", window: "", app: observation.app ?? "") }
        let own = hit.pid == observation.pid
        let app = own ? observation.app : NSRunningApplication(processIdentifier: hit.pid)?.localizedName
        let window = hit.window.isEmpty && own ? observation.window ?? "" : hit.window
        return ControlFacts(role: hit.role, label: hit.label, window: window, app: app ?? "")
    }

    private static func control(_ control: AppControl, _ number: Int, _ observation: Sight, step: String)
        -> Reach
    {
        let role = control.secure ? kAXSecureTextFieldSubrole : AppControls.role(named: control.role)
        let facts = ControlFacts(
            role: role, label: control.label ?? "", window: observation.window ?? "", app: observation.app ?? "")
        let unnamed = facts.label.isEmpty
        return Reach(
            facts: facts, name: unnamed ? "#\(number)" : facts.label, action: unnamed ? .press : .named,
            step: "\(step) " + describe(role, facts.label), judged: !unnamed, place: control.frame)
    }

    private func focus(_ observation: Sight) async -> ScreenReader.Hit? {
        guard let pid = observation.pid else { return nil }
        return await targets.focus(pid: pid)
    }

    /// A multi-line field that already holds text.
    static func replaces(_ control: AppControl) -> Bool {
        AppControls.role(named: control.role) == "AXTextArea" && !(control.value ?? "").isEmpty
    }

    /// Roles that take typed text as text.
    static let textRoles: Set<String> = ["AXTextField", "AXTextArea", "AXSearchField", "AXComboBox"]

    static func editable(_ focus: ScreenReader.Hit?) -> Bool {
        focus.map { textRoles.contains($0.role) } ?? false
    }

    /// A field where Return only searches: a search field, or a one-line field named for search
    /// that the rules don't flag. Not the browser's address bar, whose Return goes anywhere.
    static func searches(_ role: String, _ label: String) -> Bool {
        guard textRoles.contains(role), role != "AXTextArea",
            RiskRules.level(ControlFacts(role: role, label: label, window: "", app: "")) == nil
        else { return false }
        if role == "AXSearchField" { return true }
        let words = Set(label.lowercased().split(whereSeparator: { !$0.isLetter }))
        return words.contains("search") && !words.contains("address")
    }

    static func searches(_ focus: ScreenReader.Hit?) -> Bool {
        focus.map { searches($0.role, $0.label) } ?? false
    }

    /// Keys sent where `focus` is: `step` is "press cmd+return" or "type text ending in return".
    private func keys(_ step: String, at focus: ScreenReader.Hit?, _ observation: Sight) -> Reach {
        let facts = ControlFacts(
            role: focus?.role ?? "", label: focus?.label ?? "", window: focus?.window ?? observation.window ?? "",
            app: observation.app ?? "")
        let inside = focus.map { " with " + Self.describe($0.role, $0.label) + " focused" } ?? ""
        let keys = step.hasPrefix("press ") ? String(step.dropFirst(6)) : "typing"
        let name = facts.window.isEmpty ? keys : "\(keys) in \(facts.window)"
        return Reach(facts: facts, name: name, step: step + inside, judged: false)
    }

    /// A tab before a return or a space moves focus first, so the key that presses lands
    /// somewhere the gate can't read ahead of time: on a Send button, say.
    static func tabsAway(_ text: String) -> Bool {
        guard let tab = text.firstIndex(of: "\t") else { return false }
        return text[tab...].contains { $0.isNewline || $0 == " " }
    }

    /// What a click presses, by its own name: a page or group around the point names nothing.
    static func label(_ hit: ScreenReader.Hit?) -> String? {
        guard let label = hit?.label, !label.isEmpty, hit?.own == true else { return nil }
        return label
    }

    /// Keys that can submit, confirm or delete: return, space (presses the focused button),
    /// delete, and shortcuts outside the everyday ones that only move around or edit.
    static func commits(_ chord: KeyChord) -> Bool {
        if chord.modifiers.isEmpty { return ["return", "space", "delete", "forwarddelete"].contains(chord.key) }
        return !everyday.contains(chord.written)
    }

    /// Shortcuts that make, close or send something each time, so one more press is one too many. Keys on their
    /// own, and shortcuts that move around or undo, are often pressed several times on purpose.
    static func makes(_ chord: KeyChord) -> Bool {
        !chord.modifiers.isEmpty && (commits(chord) || ["cmd+n", "cmd+t", "cmd+v", "cmd+w"].contains(chord.written))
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
}
