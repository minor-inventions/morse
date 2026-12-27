import MorseModels
import Synchronization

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
        case is Silent: return true
        case AssistantError.cutOff, AssistantError.unreachable, AssistantError.offline: return true
        case AssistantError.server(let status): return status >= 500
        default: return false
        }
    }

    /// The reply said nothing for as long as the planner's `patience`.
    struct Silent: Error {}

    /// `source`, until it says nothing for the planner's `patience`: a service can take the request, hold the line open and
    /// never answer (80 s seen). With `waiting` it's left alone, since some models only think that long.
    func heard(_ source: AsyncThrowingStream<String, any Error>, waiting: Bool)
        -> AsyncThrowingStream<String, any Error>
    {
        guard !waiting else { return source }
        let (stream, output) = AsyncThrowingStream<String, any Error>.makeStream()
        let latest = Mutex(ContinuousClock.now)
        let reading = Task {
            do {
                for try await piece in source {
                    latest.withLock { $0 = .now }
                    output.yield(piece)
                }
                output.finish()
            } catch { output.finish(throwing: error) }
        }
        let watching = Task { [patience = planner.patience] in
            while true {
                let left = latest.withLock { $0 } + patience - .now
                guard left > .zero else { return output.finish(throwing: Silent()) }
                try await Task.sleep(for: left)
            }
        }
        // Ending the reply ends its request.
        output.onTermination = { _ in
            reading.cancel()
            watching.cancel()
        }
        return stream
    }

    struct Reply {
        var outcome: Outcome
        var tally: ReplyTally
        var cut: (any Error)?
    }
}
