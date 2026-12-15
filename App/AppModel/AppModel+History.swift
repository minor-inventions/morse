import Foundation
import MorseCore

/// The last week of what you said, on this Mac (docs/adr/0013-local-history.md), and
/// click-to-fix.
extension AppModel {
    /// Clear all Morse history: empties the list and deletes the file.
    func clearHistory() {
        recent = RecentDictations()
        clearHistoryFile()
    }

    /// Writes the list as it is now. A few milliseconds, after the paste.
    func saveHistory() {
        do {
            try history.save(recent)
        } catch {
            log.error("couldn't save history: \(error.localizedDescription, privacy: .public)")
        }
    }

    func clearHistoryFile() {
        do {
            // A retry may come after another dictation. Keep new entries on disk.
            if keepHistory && !recent.entries.isEmpty {
                try history.save(recent)
            } else {
                try history.clear()
            }
            // The assistant's turn timings go with it (ADR 0046).
            try TurnLog.standard.clear()
            historyClearFailures = 0
            log.info("history cleared")
        } catch {
            historyClearFailures += 1
            log.error("couldn't clear history: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Click-to-fix in the popover: next time `heard` is said, write `written`.
    /// Only what the user typed is saved, and only to `learned.txt`.
    func learn(heard: String, written: String, replacing selection: String?) -> LearnedWords.Fix? {
        do {
            let result = try AppDefaults.learned.learn(
                heard: heard, written: written, words: AppDefaults.words, replacing: selection)
            if case .spelling = result { log.info("learned a fix") }
            return result
        } catch {
            log.error("couldn't save a fix: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }
}
