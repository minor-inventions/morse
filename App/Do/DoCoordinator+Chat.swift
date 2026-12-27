import Foundation
import MorseContext
import MorseSearch
import MorseShell

extension DoCoordinator {
    func reply(
        _ text: String, to id: UUID, allowed: @escaping @MainActor () -> Bool = VisualSession.maySend
    ) -> Bool {
        guard !drive, session.runningID == id else { return false }
        guard let model, let planner else { return false }
        let incoming = AssistantRequest(
            text, entry: .chat, history: model.recent.entries, planner: planner, conversation: conversation,
            choices: choices, replying: true)
        if incoming.destination != .correction {
            canvas.stopTour()
            session.stop("Stopped for a new request")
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
        if let refused = ready(model, computer: false) {
            let context = AssistantIntent.Context(history: model.recent.entries, request: text)
            _ = begin(
                answering ? .task : .init(AssistantIntent.direct(text, context: context, entry: .chat)), text,
                model: model, front: FrontApp.current(), isLocal: !answering && FileRequest.parse(text) != nil)
            refuse(refused)
            return refresh()
        }
        model.chatFollowsRun = true
        start(text, released: .now, answering: answering, fromChat: true)
    }

}
