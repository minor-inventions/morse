import Foundation
import MorseContext
import MorseDo
import MorseModels
import MorseShell

/// The request under way (`Chat.Request` decides how it ends) and what its ending does in the app.
extension DoCoordinator {
    /// A new request, or the same one once its answer needs a drawing or the Mac (`run`, that answer's).
    /// Returns the run its work ends with. Nil when the answer lost its request, so nothing may start.
    func begin(
        _ kind: Chat.Request.Kind, _ text: String, model: AppModel, front: FrontApp? = nil, isLocal: Bool = false,
        route: RequestRoute? = nil, handing run: UUID? = nil
    ) -> UUID? {
        if let run {
            guard request?.handOff(to: kind, front: front, isLocal: isLocal, run: run) == true else { return nil }
        } else {
            request = Chat.Request(
                kind, text, id: model.recent.nextID, generation: model.assistant.selectionRevision, front: front,
                isLocal: isLocal, after: request)
        }
        choices = nil
        guard let current = request?.run else { return nil }
        request?.note(route: route, run: current)
        return current
    }

    /// Couldn't run: the request ends with the whole reason, and the pill says it in one line.
    func refuse(_ refused: Refusal) {
        if let run = request?.run { end(.failed(refused.detail ?? refused.line), run: run) }
        // Handed over by an answer: end that run, or its "Stopped" would hide the reason.
        if session.phase.isRunning { session.dismiss() }
        session.couldNotStart(refused.line, detail: refused.detail)
        // The same refusal twice in a row is no change of phase, but the pill now has this request's.
        followSession()
    }

    /// Tells the request where the session is now.
    func followSession() {
        save(
            request?.follow(
                session.phase, detail: session.failureDetail, asking: session.choices != nil,
                cardOpen: model?.chatOpen == true))
    }

    /// An ending the work vouches for. False when it came too late to count, or history doesn't take it.
    @discardableResult
    func end(_ ending: Chat.Request.Ending, run: UUID) -> Bool {
        save(request?.end(ending, run: run))
    }

    /// Only the request, corrections and answer go into a follow-up. Steps stay local.
    @discardableResult
    func save(_ ending: Chat.Request.Save?) -> Bool {
        guard let ending, let model else { return false }
        let recovery = ending.add(to: &model.recent)
        request?.recovery = recovery
        historyWrite.schedule { [weak model] in
            if let model, model.keepHistory { model.saveHistory() }
        }
        return true
    }

    static let unanswered = "I couldn’t finish that answer. Please try again."
    static let drawingChanged = "The drawing changed. Please try again."

    /// What a text answer wants once it's saved. A late or stopped answer gets none of it.
    struct Offers {
        var look: Chat.Choices.Look?
        var drawing: String?
        var memory: (change: AboutYou.Change, recalled: Int)?
    }

    func answered(
        _ words: String, wants offers: Offers, run: UUID, planner: any Planner, allowed: @escaping @MainActor () -> Bool
    ) -> String {
        guard end(.finished(words), run: run), let model, let entry = model.recent.entries.first?.id else {
            return "Stopped"
        }
        if let look = offers.look { offer(Chat.Choices(entry: entry, offering: look), model: model) }
        if let memory = offers.memory { model.remember(memory.change, recalled: memory.recalled, entry: entry) }
        // The next request cancels a drawing that isn't done.
        if let drawing = offers.drawing { illustrate(drawing, planner: planner, allowed: allowed) }
        return words
    }

    func offer(_ new: Chat.Choices, model: AppModel) {
        choices = new
        // Drive gave the keyboard back to the app. Return it only to a card still following this run.
        if model.chatFollowsRun { model.chatOpen = true }
    }
}
