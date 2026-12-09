import Foundation
import MorseModels

/// A capability that changes something on the Mac (ADR 0038 decision 2, ADR 0043): the brain
/// calls it as a native tool, and code checks the arguments and does it. Which ones must ask
/// the user first isn't up to the module or the brain: it follows from the module's `effects`
/// and the closed list in `Effect.askFirst`, enforced in one place (`Actions`).
public protocol DoCapability: Capability {
    /// What the brain is told about the tool.
    var tool: ToolSpec { get }
    /// What running it does. Anything in `Effect.askFirst` makes it ask first.
    var effects: Set<Effect> { get }
    /// Checks the arguments and does it, through `mac`. Says what Morse speaks.
    func run(_ arguments: ToolArguments, on mac: any MacActions) async -> ActionOutcome
}

extension DoCapability {
    public var channel: CapabilityChannel { .tool(tool) }
    /// Only for brains that may act (`ActionGate`); the brain decides whether to.
    public func isAvailable(_ facts: TurnFacts) -> Bool { facts.actions }
    /// The tool's own description is enough; the rules for acting are one shared section
    /// (`AssistantPrompt.acting`).
    public func prompt(_ facts: TurnFacts) -> String { "" }
    /// It must ask the user before it runs (ADR 0038 call 3).
    public var asksFirst: Bool { !effects.isDisjoint(with: Effect.askFirst) }
}

/// What an action does to the Mac or beyond it.
public enum Effect: String, Sendable, CaseIterable {
    case opensApp, startsTimer, searchesWeb
    case sends, buys, deletes, typesIntoAnotherApp, pressesInAnotherApp

    /// The closed list of effects that ask the user first (ADR 0038 call 3): sending, buying,
    /// deleting, and typing into or pressing something in another app. Opening an app, a timer
    /// and a search don't. Changing this list needs an ADR.
    public static let askFirst: Set<Effect> = [.sends, .buys, .deletes, .typesIntoAnotherApp, .pressesInAnotherApp]
}

/// How an action went, and the line Morse says about it.
public struct ActionOutcome: Sendable, Equatable {
    /// The change was made.
    public var done: Bool
    /// What Morse says: a short confirmation when done (spoken only if the brain said nothing
    /// first), or why not (always spoken).
    public var line: String
    /// What the brain reads back to answer from (a search's results), or nil when there's
    /// nothing to read: then the answer ends with the action.
    public var result: String?

    public init(done: Bool, line: String, result: String? = nil) {
        self.done = done
        self.line = line
        self.result = result
    }

    public static func done(_ line: String, result: String? = nil) -> ActionOutcome {
        ActionOutcome(done: true, line: line, result: result)
    }
    public static func notDone(_ line: String) -> ActionOutcome { ActionOutcome(done: false, line: line) }
}

/// A tool call's arguments, read from the JSON the brain wrote. Only strings and numbers.
public struct ToolArguments: Sendable, Equatable {
    public var strings: [String: String] = [:]
    public var numbers: [String: Double] = [:]

    public init(strings: [String: String] = [:], numbers: [String: Double] = [:]) {
        self.strings = strings
        self.numbers = numbers
    }

    /// Nil when the JSON isn't an object.
    public init?(json: String) {
        guard let object = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any] else {
            return nil
        }
        for (key, value) in object {
            if let text = value as? String {
                strings[key] = text
                if let number = Double(text.trimmingCharacters(in: .whitespaces)) { numbers[key] = number }
            } else if let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() {
                numbers[key] = number.doubleValue
            }
        }
    }

    /// A string argument, trimmed to one line, or nil when missing or blank.
    public func text(_ name: String) -> String? {
        let text = strings[name]?.split(whereSeparator: \.isNewline).joined(separator: " ")
            .trimmingCharacters(in: .whitespaces)
        return text?.isEmpty == false ? text : nil
    }
}

/// What actions do on the Mac, so modules stay testable: the app supplies the real one, with
/// `NSWorkspace` (no Accessibility, no prompt).
public protocol MacActions: Sendable {
    /// Opens the installed app that best matches `name`; its name, or nil when none matches.
    func openApp(named name: String) async -> String?
    /// Starts a timer that rings after `seconds`; false if it couldn't.
    func startTimer(seconds: Int, label: String?) async -> Bool
    /// Opens `url` in the user's default browser; false if it couldn't.
    func openInBrowser(_ url: URL) async -> Bool
    /// Searches the web with the user's search provider (Exa, ADR 0043): the top results, or
    /// nil when no provider is set up (no key), when a search opens the browser instead.
    /// Throws `AssistantError` when the provider fails.
    func searchWeb(_ query: String) async throws -> [ExaSearch.Result]?
}

/// The Do capabilities, in prompt and tool order, after the show ones.
public enum DoCapabilities {
    public static let all: [any DoCapability] = [OpenAppCapability(), TimerCapability(), WebSearchCapability()]
}

/// Which brains may act (ADR 0038 call 2): a brain gets Do capabilities only after it passes
/// the must-not-act evals (`just must-not-act`, `evals/assistant/must-not-act.json`), and only
/// cloud brains for now. Until a cloud brain has passed, actions stay behind a hidden switch:
/// `defaults write <bundle id> assistantActions -bool YES`.
public enum ActionGate {
    /// The hidden switch's key.
    public static let switchKey = "assistantActions"

    /// Cloud models that passed every must-not-act case, by model id. None yet: the cloud run
    /// is waiting on Savi's keys. Add one only with its results file in `evals/assistant/results/`.
    public static let passed: Set<String> = []

    /// Whether a brain may act.
    public static func allows(cloud: Bool, model: String, switchOn: Bool) -> Bool {
        cloud && (passed.contains(model) || switchOn)
    }
}
