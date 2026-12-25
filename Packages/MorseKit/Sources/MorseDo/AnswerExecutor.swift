/// Runs a question. It gets about as a task does, opening, scrolling and searching to find the
/// answer, but nobody asked for a change: a step that would make one is refused, so neither a
/// model's slip nor text on a page can cause it. What may be more than a look (a link about an
/// order, a filter's checkbox, a spot with no name) waits on the countdown, as in a task.
public struct AnswerExecutor: CommandExecutor {
    private let base: GatedExecutor

    public init(_ base: GatedExecutor) { self.base = base }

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
        guard await !base.gate.changes(command, on: observation) else {
            throw StepRefusal(
                "that could change, send or delete something, and this is a question: find the answer another way")
        }
        if let step = await base.gate.unsure(command, on: observation) { try await base.countdown(step) }
        return try await base.perform(command, on: observation)
    }
}
