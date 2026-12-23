import Foundation
import MorseCore
import MorseDictation
import MorseShell

/// What you said, kept on this Mac, and click-to-fix.
extension AppModel {
    /// The app can stay open for weeks without another request. Only the oldest entry
    /// needs a wake-up. Pruning changes recent and schedules the next one.
    func scheduleHistoryExpiry() {
        historyExpiry?.cancel()
        guard !AppDefaults.snapshotting, let expiry = recent.nextExpiry else { return }
        historyExpiry = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(max(0, expiry.timeIntervalSinceNow))) } catch { return }
            guard let self else { return }
            pruneHistory()
            if pill.showsChat { showPill() }
        }
    }

    func pruneHistory() {
        endStalePrivateChat()
        let before = recent.saved
        recent.prune(now: .now)
        if historyUpdateFailures > 0 {
            syncHistoryFiles()  // Retry from the current list, preserving newer entries.
        } else if keepHistory && recent.saved != before {
            saveHistory()
        }
    }

    /// Clear all Morse history: empties the list and deletes the file.
    func clearHistory() {
        dictation.forgetPrevious()
        suggestedSpelling = nil
        doing.resetVisuals()
        diagnostics.clear()
        doing.visualPacing.clear()
        recent.removeAll()
        if chatFollowsRun && doing.showsEnding { doing.dismissEnding() }
        if pill.showsChat { showPill() }
        totals = DailyTotals()
        aboutYou = AboutYou()
        memoryNote = nil
        syncHistoryFiles()
    }

    /// Writes the list as it is now. A few milliseconds, after the paste.
    func saveHistory() {
        do {
            try history.save(recent)
        } catch {
            // Even an append can evict the oldest entry from the file.
            historyUpdateFailures += 1
            log.error("couldn't save history: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// The daily counts as they are now. Under a millisecond, after the paste.
    func saveTotals() {
        do {
            try totalsFile.save(totals)
        } catch {
            log.error("couldn't save daily counts: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// The popover's summary again, on its first opening after midnight: a new day starts
    /// a new week.
    func refreshInsightsForToday() {
        if !Calendar.current.isDate(insightsBuilt, inSameDayAs: .now) { rebuildInsights() }
    }

    /// At launch with history on: the counts on disk, or the first time, what history holds.
    func loadTotals() {
        if let saved = totalsFile.load() {
            totals = saved
        } else {
            totals = DailyTotals(backfilling: recent.entries)
            if !totals.days.isEmpty { saveTotals() }
        }
    }

    func syncHistoryFiles() {
        do {
            // A retry may come after another dictation. Keep new entries on disk.
            if keepHistory && !recent.saved.isEmpty {
                try history.save(recent)
            } else {
                try history.clear()
            }
            if keepHistory && !totals.days.isEmpty {
                try totalsFile.save(totals)
            } else {
                try totalsFile.clear()
            }
            if keepHistory { try aboutYouFile.save(aboutYou) } else { try aboutYouFile.clear() }
            try history.clearOldTimings()
            historyUpdateFailures = 0
            log.info("history files updated")
        } catch {
            historyUpdateFailures += 1
            log.error("couldn't update history: \(error.localizedDescription, privacy: .public)")
        }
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
