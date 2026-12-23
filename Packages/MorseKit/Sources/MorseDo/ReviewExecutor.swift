/// A screen review can answer or point, even if the planner proposes input.
public struct ReviewExecutor: CommandExecutor {
    private let base: any CommandExecutor
    public init(_ base: any CommandExecutor) { self.base = base }
    public var isLive: Bool { base.isLive }
    public var readOnly: Bool { true }
    public var calendar: CalendarDesk? { base.calendar }

    public func perform(_ command: AgentCommand, on observation: Sight) async throws -> String {
        switch command {
        case .say, .show, .ask, .done, .calendar(.find):
            return try await base.perform(command, on: observation)
        default:
            throw StepRefusal("This is a read-only review. Answer or point without interacting.")
        }
    }
}
