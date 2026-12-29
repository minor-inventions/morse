import Foundation
import MorseCore
import MorseDictation
import MorseDo
import MorseShell

/// What you said, kept on this Mac, and click-to-fix.
extension AppModel {
    func pruneHistory() {
        endStalePrivateChat()
        history.prune()
    }

    /// Clear all Morse history: empties the list and deletes the file.
    func clearHistory() {
        dictation.forgetPrevious()
        suggestedSpelling = nil
        doing.resetVisuals()
        diagnostics.clear()
        doing.visualPacing.clear()
        history.clear()
        memoryNote = nil
        if chatFollowsRun && doing.showsEnding { doing.dismissEnding() }
        if pill.showsChat { showPill() }
    }

    /// Click-to-fix in the popover: next time `heard` is said, write `written`.
    /// Only what the user typed is saved, and only to `learned.txt`.
    func learn(heard: String, written: String, replacing selection: String?) -> UserWords.Fix? {
        do {
            let result = try AppDefaults.dictionary.learn(
                heard: heard, written: written, replacing: selection)
            if case .spelling = result { log.info("learned a fix") }
            return result
        } catch {
            log.error("couldn't save a fix: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }
}
