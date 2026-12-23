import Foundation
import MorseDo
import MorseModels
import MorseShell

extension DoCoordinator {
    /// What a text answer wants once it's finished and saved. A stopped answer gets none of it.
    struct Offers {
        var drawing: (what: String, planner: any Planner, allowed: @MainActor () -> Bool)?
        var memory: (change: AboutYou.Change, recalled: Int)?
    }

    /// The next request cancels a drawing that isn't done.
    func settleOffers(after phase: AgentSession.Phase) {
        guard !phase.isRunning else { return }
        let offers = offered
        offered = Offers()
        guard case .finished = phase, let model else { return }
        if let memory = offers.memory, let entry = model.recent.entries.first(where: \.isAssistant)?.id {
            model.remember(memory.change, recalled: memory.recalled, entry: entry)
            refresh()
        }
        if let drawing = offers.drawing {
            illustrate(drawing.what, planner: drawing.planner, allowed: drawing.allowed)
        }
    }
}
