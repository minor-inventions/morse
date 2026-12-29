extension Workflow.Replay {
    /// A pause during the privacy check invalidates it. Once dispatched, an open is
    /// never retried, even if the executor throws before acknowledging it.
    func openDestinations(in run: AgentRun) async throws {
        let replies = RunReplies.current
        for target in targets {
            repeat {
                _ = try await replies?.waitForResume()
                try Task.checkCancellation()
                try await run.observer.check()
            } while replies?.paused == true
            try GatedExecutor.stillWanted()
            _ = try await QuickCommand.$opening.withValue(true) {
                try await Workflow.$replaying.withValue(true) {
                    try await run.executor.perform(.open(target), on: Sight(app: nil))
                }
            }
            if run.executor.isLive {
                replies?.openedDestination()
                _ = try await replies?.waitForResume()
                try Task.checkCancellation()
                await run.observer.follow(target)
            }
        }
        while replies?.finishIfEmpty() == false {
            _ = try await replies?.waitForResume()
        }
        try Task.checkCancellation()
    }
}
