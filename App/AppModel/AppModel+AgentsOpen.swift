import Foundation
import MorseAgentWaiting

/// Going back to a waiting session from Morse's face (ticket 3 of "agents tell Morse they're
/// waiting" builds it: the T3 Code thread, the terminal window, the editor's folder, and clearing).
extension AppModel {
    /// A click on Morse at rest while something waits: the hover list's first line, the newest
    /// that needs you, else the newest that's done.
    func openTopAgent() {
        guard let top = agentsWaiting.top else { return }
        openAgent(top)
    }

    /// Goes back to `item`'s session. Not built yet: nothing happens, and Debug says so.
    func openAgent(_ item: Waiting.Item) {
        #if DEBUG
            // Counts only, never the session or its folder.
            log.info("agents waiting: open the first of \(self.agentsWaiting.summary, privacy: .public) (not built yet)")
        #endif
    }
}
