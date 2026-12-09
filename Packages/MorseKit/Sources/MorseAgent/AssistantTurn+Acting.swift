import MorseModels
import MorseOverlay
import Synchronization

extension AssistantTurn {
    /// A sentence to speak, and its marks being found.
    struct Said: Sendable {
        var sentence: MarkedSentences.Sentence
        /// Where its marks go, once found; nil with no marks or nothing to draw on.
        var marks: Task<[Placement.Result], Never>?
        /// What it adds to the board.
        var step: Visual.Step?
        /// The part of the page it lights up.
        var light: Int?
    }

    /// Runs the brain's tool calls, in order, and queues what Morse says about them: a fixed
    /// line when the brain said nothing first, and always why one didn't run. Returns the round
    /// to send back when one has something for the brain to answer from (a search), else nil.
    /// Without `actions` (no tools were offered) a call runs nothing and is only counted.
    func act(
        _ calls: [ToolCall], after wrote: String, into feed: AsyncStream<Said>.Continuation,
        answer: borrowing Mutex<Answer>
    ) async -> ToolRound? {
        guard !calls.isEmpty else { return nil }
        guard let actions else {
            answer.withLock { $0.refusedActions += calls.count }
            return nil
        }
        var results: [String] = []
        var goesOn = false
        for call in calls {
            guard !Task.isCancelled else { return nil }
            let spoke = answer.withLock { !$0.text.isEmpty }
            let reply = await actions.run(call, spoke: spoke)
            results.append(reply.result)
            goesOn = goesOn || reply.goesOn
            if let line = reply.line {
                answer.withLock { $0.text += $0.text.isEmpty ? line : " " + line }
                feed.yield(Said(sentence: MarkedSentences.Sentence(line)))
            }
        }
        let (ran, refused) = actions.counts
        answer.withLock {
            $0.actions = ran
            $0.refusedActions = refused
        }
        return goesOn ? ToolRound(text: wrote, calls: calls, results: results) : nil
    }
}
