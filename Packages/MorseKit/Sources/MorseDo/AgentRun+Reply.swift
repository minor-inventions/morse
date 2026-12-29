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
    func heard(_ source: AsyncThrowingStream<String, any Error>, waiting: Bool, patience: Duration)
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
        let watching = Task {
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

    /// Run each whole line as it arrives. Never run the partial last line of a cut reply.
    func read(_ request: PlannerTurn, planner: any Planner, on observation: Sight, state: inout State)
        async throws -> Reply
    {
        if RunReplies.current?.paused == true { return Reply(outcome: .lookAgain, tally: ReplyTally()) }
        let turn = state.turn
        state.record(.request) { .requested(turn: turn, at: $0) }
        var lines = CommandStream(richAnswer: richAnswer)
        var started = false
        var lined = false
        var tally = ReplyTally()
        var outcome = Outcome.next
        // The provider's counts arrive with the reply (OpenAI's only once it completes).
        let (request, counts) = CacheCounts.attach(to: request)
        defer { counts.get().map(state.markTokens) }
        // Only the reply's own errors can be a cut-off: a step's error always ends the run.
        let source =
            state.session?.plan(request)
            ?? heard(planner.plan(request), waiting: state.waits, patience: planner.patience)
        let replies = RunReplies.current
        var reply = (replies?.listen(source) ?? source).makeAsyncIterator()
        defer { replies?.stopListening() }
        reading: while true {
            let next: String?
            do { next = try await reply.next() } catch let error where state.session == nil && Self.cutOff(error) {
                if error is Silent { state.waits = true }
                return Reply(outcome: outcome, tally: tally, cut: error)
            }
            try Task.checkCancellation()
            if replies?.pending == true { return Reply(outcome: .lookAgain, tally: tally) }
            guard let text = next else { break }
            tally.text += text.utf8.count
            // Leaving the reply's loop ends its stream, which cancels the request.
            guard tally.text <= AgentRun.mostText else { throw AgentError.runaway }
            if !started {
                started = true
                state.record(.firstToken) { .firstText(turn: turn, at: $0) }
            }
            for line in lines.feed(text) {
                if !lined {
                    lined = true
                    state.mark(.firstLine)
                }
                outcome = try await state.handle(line, on: observation, tally: &tally)
                if outcome != .next { break reading }
            }
        }
        // The planner said its reply is complete: a last line without a newline counts.
        if outcome == .next {
            for line in lines.finish() {
                if !lined {
                    lined = true
                    state.mark(.firstLine)
                }
                outcome = try await state.handle(line, on: observation, tally: &tally)
                if outcome != .next { break }
            }
        }
        return Reply(outcome: outcome, tally: tally, cut: nil)
    }
}
