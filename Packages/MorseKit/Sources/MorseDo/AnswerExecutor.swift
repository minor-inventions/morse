import Synchronization

/// Runs a question. It gets about as a task does, opening, scrolling and searching to find the
/// answer, but nobody asked for a change: a step that would wait on the countdown (send, delete,
/// pay, keys that could) is refused instead, so text on a page can't cause one. A click on a spot
/// with no name still counts down: many apps' rows have none, and refusing them hides the answer.
public struct AnswerExecutor: CommandExecutor {
    private let base: any CommandExecutor
    private let refused: Refused

    private final class Refused: Sendable { let last = Mutex(false) }

    /// `make` builds the gated executor around the countdown it's given: `confirm` for a click on a spot
    /// Morse can't name, a refusal for the rest.
    public init(
        confirm: @escaping @Sendable (Confirmation) async -> Bool,
        _ make: (@escaping @Sendable (Confirmation) async -> Bool) -> any CommandExecutor
    ) {
        let refused = Refused()
        self.refused = refused
        base = make { step in
            let unnamed = step.action == .click
            refused.last.withLock { $0 = !unnamed }
            return unnamed ? await confirm(step) : false
        }
    }

    public var isLive: Bool { base.isLive }
    public var reachesBehind: Bool { base.reachesBehind }
    public var answersOnly: Bool { true }
    public var calendar: CalendarDesk? { base.calendar }
    public var gmail: GmailUse? { base.gmail }
    public func prepare(_ observation: Sight) async { await base.prepare(observation) }
    public func verifies(_ command: AgentCommand, on observation: Sight) -> Bool {
        base.verifies(command, on: observation)
    }

    public func perform(_ command: AgentCommand, on observation: Sight) async throws -> String {
        switch command {
        case .calendar(.add), .calendar(.move), .open(.gmail(.draft)), .open(.mail): throw Self.changes
        default: break
        }
        do { return try await base.perform(command, on: observation) } catch AgentError.stopped {
            // The user stopping a countdown ends the run; one never shown is a step refused.
            guard refused.last.withLock({ $0 }), !Task.isCancelled else { throw AgentError.stopped }
            throw Self.changes
        }
    }

    static let changes = StepRefusal(
        "that could change, send or delete something, and this is a question: find the answer another way")
}
