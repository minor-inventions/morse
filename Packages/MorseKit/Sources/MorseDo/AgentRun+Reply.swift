import MorseModels

extension AgentRun {
    /// What a line leaves the run to do.
    enum Outcome: Equatable {
        /// Read the reply's next line.
        case next
        /// `done`: the task is complete.
        case finished(String?)
        /// `ask`: the run waits on the user's answer, which comes as the next request.
        case asked(String, [String])
        /// A refused step, or a `done` the run doesn't believe yet: stop reading the reply and
        /// look again.
        case lookAgain
    }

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
