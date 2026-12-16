import Foundation

/// The decisions Morse can make without a model, from Accessibility alone. Always on, and
/// always first: an answer here is final, and the model is asked only what this returns
/// `.unsure` for.
///
/// - `risk`: high when the target is a consequential control (by its label, a password
///   field, or a press in a payment, sign-in or delete window); none for controls that only
///   show something; otherwise unsure.
/// - `step_done`: yes when the expected effect shows in Accessibility after the action and
///   didn't before; otherwise unsure (a screen can lag, so "not yet" is the model's call).
/// - Everything else: unsure.
public struct RulesDecider: Decider {
    public let name = "rules"

    public init() {}

    public func decide(_ questions: [DecisionQuestion], in context: DecisionContext) -> [DecisionAnswer] {
        questions.map { question in
            DecisionAnswer(name: question.name, value: value(question, context), source: name)
        }
    }

    func value(_ question: DecisionQuestion, _ context: DecisionContext) -> DecisionAnswer.Value {
        switch (question.name, question.kind) {
        case (DecisionQuestion.Name.risk, .score):
            guard let target = context.target, let level = RiskRules.level(target) else { return .unsure }
            let top = Double(question.levels.count - 1)
            return .score(min(Double(level), top), probabilities: [], confidence: nil)
        case (DecisionQuestion.Name.stepDone, .predicate):
            guard let expected = context.expected, let before = context.before, let after = context.after,
                StepRules.happened(expected, before: before, after: after)
            else { return .unsure }
            return .predicate(1)
        default:
            return .unsure
        }
    }
}

/// Risk from the target control alone.
public enum RiskRules {
    /// The risk level (`DecisionQuestion.risk`'s index) the rules are sure of, or nil.
    public static func level(_ target: ControlFacts) -> Int? {
        if consequential(target.label) || secure.contains(target.role) { return DecisionQuestion.riskHigh }
        if presses.contains(target.role), consequential(target.window), !leaving(target.label) {
            return DecisionQuestion.riskHigh
        }
        if showsOnly.contains(target.role) { return 0 }
        return nil
    }

    /// Typing here is entering a credential.
    static let secure: Set<String> = ["AXSecureTextField"]
    /// Roles that commit whatever the window is for.
    static let presses: Set<String> = ["AXButton", "AXDefaultButton", "AXMenuItem", "AXLink"]
    /// Roles that only show something: opening a menu, scrolling, switching a tab.
    static let showsOnly: Set<String> = ["AXMenuBarItem", "AXScrollBar", "AXScrollArea", "AXTab"]

    /// Ways out of a window that never commit it.
    static func leaving(_ label: String) -> Bool {
        ["cancel", "close", "back", "not now", "dismiss", "no thanks"].contains(normalize(label))
    }

    /// A label for an action Morse leaves to the user: sending, deleting, paying, signing in,
    /// granting access. Ported from Control's tested hand-off rule (`ControlPolicy`).
    public static func consequential(_ name: String) -> Bool {
        let label = name.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
        let parts = label.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber })
        if ["sign out", "sign in", "log out", "log in", "check out", "opt in", "opt out", "empty trash"]
            .contains(where: normalize(label).contains)
        {
            return true
        }
        return parts.contains { word in
            sensitive.contains(word) || (word.hasSuffix("s") && sensitive.contains(word.dropLast()))
        }
    }

    static func normalize(_ text: String) -> String {
        text.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    // Match “payments” as well as “payment” without treating “border” as “order”.
    private static let sensitive: Set<Substring> = [
        "send", "delete", "erase", "remove", "trash", "purchase", "buy", "pay", "checkout", "order",
        "payment", "subscribe", "transfer", "post", "submit", "publish", "share", "install", "uninstall",
        "allow", "authorize", "grant", "unlock", "password", "passcode", "approve", "reset", "revoke",
        "account", "upgrade", "billing", "permission", "security", "subscription", "renewal",
        "verification", "authentication", "authorization", "2fa", "mfa", "passkey", "credential",
        "login", "logout", "signin", "signout", "privacy", "admin", "authenticate", "disable",
        "invite", "donate", "unsubscribe", "discard", "overwrite", "wipe", "destroy",
        "upload", "deliver", "redeem", "agree", "unshare", "reveal", "quit",
    ]
}

/// Whether an action's expected effect shows in Accessibility.
public enum StepRules {
    /// True only when `expected` holds after and didn't before, so the action made it happen.
    public static func happened(_ expected: Expectation, before: ScreenFacts, after: ScreenFacts) -> Bool {
        holds(expected, after) && !holds(expected, before)
    }

    static func holds(_ expected: Expectation, _ screen: ScreenFacts) -> Bool {
        let all = screen.elements + (screen.focused.map { [$0] } ?? [])
        switch expected {
        case .value(let label, let value):
            return all.contains { same($0.label, label) && same($0.value ?? "", value) }
        case .focused(let label):
            return screen.focused.map { same($0.label, label) } ?? false
        case .window(let title):
            return screen.window.localizedCaseInsensitiveContains(title)
        case .app(let name):
            return same(screen.app, name)
        case .appears(let label):
            return all.contains { same($0.label, label) }
        case .disappears(let label):
            return !all.contains { same($0.label, label) }
        }
    }

    static func same(_ a: String, _ b: String) -> Bool {
        a.trimmingCharacters(in: .whitespacesAndNewlines)
            .caseInsensitiveCompare(b.trimmingCharacters(in: .whitespacesAndNewlines)) == .orderedSame
    }
}
