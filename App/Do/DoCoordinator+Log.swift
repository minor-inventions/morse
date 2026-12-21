import MorseDo

extension DoCoordinator {
    /// Milliseconds and outcomes only, never what was said or done; kept (notice), so a
    /// request can be read back after the fact.
    func logTimings(_ phase: AgentSession.Phase, visual: Bool) {
        switch phase {
        case .acting:
            if let first = session.firstAction, !loggedFirst {
                loggedFirst = true
                let ms = Int((first / .milliseconds(1)).rounded())
                log.notice("key release to first step: \(ms, privacy: .public) ms")
            }
        case .confirming: log.notice("countdown")
        case .finished where visual:
            log.notice("visual response ended, see local diagnostics for delivery outcome")
        case .finished: log.notice("request ended: finished")
        case .failed:
            log.notice("request ended: failed (\(self.session.failure ?? "before it ran", privacy: .public))")
        case .stopped: log.notice("request ended: stopped")
        case .listening: loggedFirst = false
        case .idle, .thinking: break
        }
    }
}
