import Foundation
import MorseContext
import MorseModels
import MorseShell

extension DoCoordinator {
    func reply(
        _ text: String, to id: UUID, allowed: @escaping @MainActor () -> Bool = VisualSession.maySend
    ) -> Bool {
        guard !drive, session.runningID == id else { return false }
        if let handled = session.interrupt(text, to: id) { return handled }
        return routeInput(text, fromChat: true, replyingTo: id, allowed: allowed)
    }

    /// Bind references before stopping a task can add a new history entry.
    func routeInput(
        _ text: String, fromChat: Bool, released: ContinuousClock.Instant = .now, replyingTo id: UUID? = nil,
        allowed: @escaping @MainActor () -> Bool = VisualSession.maySend
    ) -> Bool {
        guard let model, model.assistant.isOn else { return false }
        let history = model.recent.entries
        let previous = request
        let offered = choices
        let context = conversation
        let entry: IntentPrior.Entry = fromChat ? .chat : .shortcut
        func bind(_ planner: (any Planner)?) -> AssistantRequest {
            AssistantRequest(
                text, entry: entry, history: history, planner: planner, conversation: context,
                choices: offered, replying: id != nil, previousRequest: previous)
        }
        var incoming = bind(nil)
        if let id, incoming.destination == .correction {
            guard session.reply(text, to: id) else { return false }
            canvas.stopTour()
            request?.correct(text)
            return true
        }
        if id != nil {
            canvas.stopTour()
            session.stop("Stopped for a new request")
        }
        // A reply can reuse the running task’s planner. Settings changes already invalidate it.
        if id == nil || !incoming.needsPlanner || model.assistant.brain != .cloud { planner = nil }
        drive = AppDefaults.shared.bool(forKey: Self.driveKey)
        if incoming.needsPlanner, model.assistant.brain == .cloud {
            if planner == nil, let refused = ready(model) {
                _ = begin(
                    .init(AssistantIntent.direct(text, context: incoming.context, entry: entry)),
                    text, model: model, front: FrontApp.current())
                refuse(refused)
                return true
            }
            if incoming.needsContextPolicy { incoming = bind(planner) }
        }
        return startVisual(
            text, fromChat: fromChat, model: model, planner: planner,
            released: released, incoming: incoming, allowed: allowed)
    }

    /// Keep the field open for Background. Drive needs the keyboard back.
    func send(_ text: String, answering: Bool = false) {
        guard AppDefaults.launch.acceptsInput else { return }
        guard let model, takesRequests, !session.phase.isRunning else { return }
        canvas.stopTour()
        model.chatFollowsRun = true
        start(text, released: .now, answering: answering, fromChat: true)
    }

}
