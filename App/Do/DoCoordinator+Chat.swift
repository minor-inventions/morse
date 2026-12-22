import Foundation
import MorseContext
import MorseSearch
import MorseShell

extension DoCoordinator {
    func reply(
        _ text: String, to id: UUID, allowed: @escaping @MainActor () -> Bool = VisualSession.maySend
    ) -> Bool {
        guard !drive, session.runningID == id else { return false }
        // A drawing is a new task, never a correction for the computer driver.
        if AssistantIntent.startsContentTurn(text) || VisualRoute.choose(text, context: .fresh, entry: .chat) == .draw {
            guard let model, let planner else { return false }
            canvas.stopTour()
            session.dismiss()
            return startVisual(text, fromChat: true, model: model, planner: planner, allowed: allowed)
        }
        guard session.reply(text, to: id) else { return false }
        canvas.stopTour()
        lastSaid = nil
        record?.turn.correct(text)
        return true
    }

    /// Keep the field open for Background. Drive needs the keyboard back.
    func send(_ text: String, answering: Bool = false) {
        guard AppDefaults.launch.acceptsInput else { return }
        guard let model, takesRequests, !session.phase.isRunning else { return }
        canvas.stopTour()
        if let refused = ready(model, computer: false) {
            let local = !answering && FileRequest.parse(text) != nil
            record = local ? nil : (Chat.Live(id: model.recent.nextID, request: text, steps: []), FrontApp.current())
            session.couldNotStart(refused.line, detail: refused.detail)
            return refresh()
        }
        model.chatFollowsRun = true
        start(text, released: .now, answering: answering, fromChat: true)
    }

}
