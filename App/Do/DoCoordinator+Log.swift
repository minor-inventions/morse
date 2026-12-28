import MorseDo
import MorseModels

extension DoCoordinator {
    func beginAssistantTrace(_ model: AppModel, fromChat: Bool, planner: (any Planner)?) {
        loggedFirst = false
        assistantTrace?.finish(.stopped)
        assistantTrace = model.diagnostics.begin(
            route: .act, chat: fromChat, provider: planner?.provider ?? "Mac",
            model: planner?.model ?? "", feature: .assistant, initial: .planner)
    }

    /// Milliseconds and outcomes only, never what was said or done; kept (notice), so a
    /// request can be read back after the fact.
    func logTimings(_ phase: AgentSession.Phase) {
        // A drawing, or a question that got no answer: its own trace says what came of it.
        let visual =
            switch (request?.kind, request?.ending) {
            case (.text, .finished), (.task, _), (.continuing, _), (nil, _): false
            case (.text, _), (.drawing, _): true
            }
        if !visual, let trace = assistantTrace {
            switch phase {
            case .acting: break
            case .confirming: trace.event(.control, .confirm)
            case .failed:
                trace.assistantFailed(session.failure)
                assistantTrace = nil
            case .finished:
                trace.finish(.committed)
                assistantTrace = nil
            case .idle, .stopped:
                trace.finish(.stopped)
                assistantTrace = nil
            case .listening, .thinking: break
            }
        }
        switch phase {
        case .acting:
            if let first = session.firstAction, !loggedFirst {
                loggedFirst = true
                let ms = Int((first / .milliseconds(1)).rounded())
                assistantTrace?.event(.control, .measured, spanMS: ms)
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
