import Foundation
import MorseCore
import MorseDictation
import MorseDo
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
        syncHistoryFiles(clearTotals: true)
    }

    /// Capture the current value after paste. Pruning, encoding and I/O run off the UI thread.
    func saveHistory() {
        guard keepHistory, recent.recovery != .unreadable else { return }
        historyWriter.schedule { [history, recent] in
            try history.save(recent)
        } onFailure: { [weak self] in
            // Even an append can evict the oldest entry from the file.
            self?.historyUpdateFailures += 1
            self?.log.error("couldn't save history")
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
        do {
            if let saved = try totalsFile.load() {
                totals = saved
            } else {
                totals = DailyTotals(backfilling: recent.entries)
                if !totals.days.isEmpty { saveTotals() }
            }
        } catch {
            totals = DailyTotals(backfilling: recent.entries)
            log.error("couldn't read daily counts, keeping counts in memory")
        }
    }

    func syncHistoryFiles(clearTotals: Bool = false) {
        historyWriter.invalidate()
        // A failure deleting one file mustn't leave all the others on disk.
        var failed = false
        func update(_ action: () throws -> Void) {
            do { try action() } catch { failed = true }
        }
        update {
            if !keepHistory {
                try history.clear()
                recent.didDeleteFile()
            } else if recent.recovery != .unreadable {
                // A retry may come after another dictation. Keep new entries on disk.
                try history.save(recent)
            }
        }
        update {
            if keepHistory && !clearTotals {
                try totalsFile.save(totals)
            } else {
                try totalsFile.clear()
            }
        }
        update {
            if keepHistory { try aboutYouFile.save(aboutYou) } else { try aboutYouFile.clear() }
        }
        if !keepHistory || clearTotals || doing.workflows.deletionPending {
            doing.privateWorkflows = .init(privateChat: true)
            update { try doing.workflows.clear() }
        }
        update { try history.clearOldTimings() }
        if failed {
            historyUpdateFailures += 1
            log.error("couldn't update history")
        } else {
            historyUpdateFailures = 0
            log.info("history files updated")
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
