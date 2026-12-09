import MorseModels
import Synchronization

extension AssistantTurn {
    /// Runs the brain's tool calls, in order, and queues what Morse says about them: a fixed
    /// line when the brain said nothing first, and always why one didn't run. Without `actions`
    /// (no tools were offered) a call runs nothing and is only counted.
    func act(
        _ calls: [ToolCall], into feed: AsyncStream<Said>.Continuation, answer: borrowing Mutex<Answer>
    ) async {
        guard !calls.isEmpty else { return }
        guard let actions else {
            answer.withLock { $0.refusedActions += calls.count }
            return
        }
        for call in calls {
            guard !Task.isCancelled else { return }
            let spoke = answer.withLock { !$0.text.isEmpty }
            if let line = await actions.run(call, spoke: spoke) {
                answer.withLock { $0.text += $0.text.isEmpty ? line : " " + line }
                feed.yield(Said(sentence: MarkedSentences.Sentence(line)))
            }
        }
        let (ran, refused) = actions.counts
        answer.withLock {
            $0.actions = ran
            $0.refusedActions += refused
        }
    }
}
