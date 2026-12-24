import MorseModels

extension AgentRun {
    /// Only stateless planners can retry a broken stream.
    static func cutOff(_ error: any Error) -> Bool {
        switch error {
        // A connection lost mid-reply arrives as offline (`AssistantError(URLError)`).
        case AssistantError.cutOff, AssistantError.unreachable, AssistantError.offline: return true
        case AssistantError.server(let status): return status >= 500
        default: return false
        }
    }

    struct Reply {
        var outcome: Outcome
        var tally: ReplyTally
        var cut: (any Error)?
    }
}
