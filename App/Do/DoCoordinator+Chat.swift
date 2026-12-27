import Foundation
import MorseContext
import MorseSearch
import MorseShell

extension DoCoordinator {
    func reply(
        _ text: String, to id: UUID, allowed: @escaping @MainActor () -> Bool = VisualSession.maySend
    ) -> Bool {
        guard !drive, session.runningID == id else { return false }
        guard let model, model.assistant.isOn else { return false }
        let incoming = AssistantRequest(
            text, entry: .chat, history: model.recent.entries, planner: planner, conversation: conversation,
            choices: choices, replying: true)
        if incoming.destination != .correction {
            canvas.stopTour()
            session.stop("Stopped for a new request")
            if planner == nil, model.assistant.brain == .cloud, incoming.macCommand == nil {
                if let refused = ready(model) {
                    _ = begin(.text, text, model: model)
                    refuse(refused)
                    return true
                }
                return startVisual(text, fromChat: true, model: model, planner: planner, allowed: allowed)
            }
            return startVisual(
                text, fromChat: true, model: model, planner: planner, incoming: incoming, allowed: allowed)
        }
        guard session.reply(text, to: id) else { return false }
        canvas.stopTour()
        request?.correct(text)
        return true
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
