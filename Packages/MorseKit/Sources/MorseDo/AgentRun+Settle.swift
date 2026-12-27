extension AgentRun.State {
    /// Waits for the screen after steps ran on it, then for a page they started loading, so the
    /// planner doesn't spend a call on `wait`. True when that page still hadn't finished.
    func settled(after acted: Sight?, _ observer: any Observer) async throws -> Bool {
        guard let acted else { return false }
        let settling = clock.now
        await observer.settle(after: acted)
        // Esc while it settled: no look after a stop.
        try Task.checkCancellation()
        mark(.settle, took: Self.ms(clock.now - settling))
        guard let page = await observer.waitForPage(after: acted) else { return false }
        try Task.checkCancellation()
        mark(.load, took: Self.ms(page.took))
        return !page.loaded
    }
}
