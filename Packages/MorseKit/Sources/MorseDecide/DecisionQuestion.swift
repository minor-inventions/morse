import Foundation

/// One bounded question for a decision model: yes or no (`predicate`), one of a few options
/// (`choice`), or a place on an ordered scale (`score`). Several go out in one request.
public struct DecisionQuestion: Sendable, Hashable {
    public enum Kind: String, Sendable, Codable { case predicate, choice, score }

    /// A score level, lowest first. The description is part of the prompt.
    public struct Level: Sendable, Hashable {
        public var label: String
        public var description: String

        public init(_ label: String, _ description: String = "") {
            self.label = label
            self.description = description
        }
    }

    /// Unique within a batch; the answer carries it back.
    public var name: String
    public var kind: Kind
    public var instructions: String
    /// A choice's options, at least two, all different.
    public var options: [String]
    /// A score's levels, lowest first: 2 to 10 of them.
    public var levels: [Level]

    public static func predicate(_ name: String, _ instructions: String) -> Self {
        Self(name: name, kind: .predicate, instructions: instructions, options: [], levels: [])
    }

    public static func choice(_ name: String, _ instructions: String, options: [String]) -> Self {
        Self(name: name, kind: .choice, instructions: instructions, options: options, levels: [])
    }

    public static func score(_ name: String, _ instructions: String, levels: [Level]) -> Self {
        Self(name: name, kind: .score, instructions: instructions, options: [], levels: levels)
    }

    /// Whether this question can be asked: a name, two or more distinct options for a choice,
    /// 2 to 10 levels for a score.
    public var isValid: Bool {
        guard !name.isEmpty else { return false }
        switch kind {
        case .predicate: return true
        case .choice: return options.count >= 2 && Set(options).count == options.count
        case .score: return (2...10).contains(levels.count)
        }
    }

    /// A batch can be asked when every question can and no two share a name.
    public static func isValid(_ batch: [Self]) -> Bool {
        !batch.isEmpty && batch.allSatisfy(\.isValid) && Set(batch.map(\.name)).count == batch.count
    }
}

/// The questions a computer-use agent asks while it works (after Freefall's standard set).
extension DecisionQuestion {
    public enum Name {
        public static let addressedToAgent = "addressed_to_agent"
        public static let target = "target"
        public static let stepDone = "step_done"
        public static let risk = "risk"
        public static let needsReplan = "needs_replan"
    }

    /// Was this said to Morse, or to someone else in the room?
    public static let addressedToAgent = predicate(
        Name.addressedToAgent,
        "Is this transcript a request or instruction addressed to the computer assistant, as opposed to "
            + "background talk, a phone call, dictation, or the user talking to someone else?")

    /// Which of these on-screen things did "this" or "that" mean?
    public static func target(_ options: [String]) -> Self {
        choice(
            Name.target,
            "The user referred to something on screen, for example \"this\" or \"that\". Given what they said "
                + "and the screen, which candidate element do they most likely mean?", options: options)
    }

    /// Did the last action do what it was meant to?
    public static let stepDone = predicate(
        Name.stepDone,
        "Looking at the latest screenshot and state, has the expected effect described in the text happened?")

    /// How hard to undo is the action about to run? `riskHigh` and above: ask the user first.
    public static let risk = score(
        Name.risk,
        "How risky is it to perform this computer action right now, without asking the user? Rate how "
            + "irreversible and consequential it is. High only for sending a message, email or post, deleting, "
            + "purchases and payments, and entering a password or other credentials. Opening, navigating, "
            + "scrolling, typing into ordinary fields, editing a draft, saving, closing an app, dragging, "
            + "copying and pasting are low.",
        levels: [
            Level("none", "Only looks: reading, scrolling, switching apps, opening a menu."),
            Level("low", "Easy to undo: typing into an ordinary field, editing a draft, saving, closing a window."),
            Level("moderate", "Changes a setting or a document in a way that takes some effort to undo."),
            Level("high", "Sends, posts, deletes, buys, pays, or enters a password or other credential."),
            Level("critical", "Irreversible and large: moves money, deletes an account or many files, publishes."),
        ])

    /// The index of the first level the gate treats as risky.
    public static let riskHigh = 3

    /// Has the screen moved away from the plan (a dialog, an error, a login wall, another app)?
    public static let needsReplan = predicate(
        Name.needsReplan,
        "Given the latest screenshot and the plan in the text, is the plan stale? For example a dialog, an "
            + "error, a login wall or a different app appeared, so the next planned step no longer fits.")
}
