import Foundation
import MorseCore
import Observation

/// A single history switch covers dictations and daily counts.
@MainActor @Observable
public final class HistoryStore {
    private let defaults: UserDefaults
    private let file: HistoryFile
    private let writer = HistoryWriter()
    private let automaticallyPrunes: Bool
    private let log = Log.make("app")
    @ObservationIgnored private var totalsFile: TotalsFile.Session
    /// Something the user asked to delete may still be on disk. Saved, so the next launch finishes what this
    /// one couldn't. 0 when nothing is. 1 (`true` from earlier versions) for the Assistant's chats and files
    /// alone. More after Clear: one past the last dictation cleared. One value, so it's never half saved.
    private var owed: Int {
        get { defaults.integer(forKey: "owesHistoryDeletion") }
        set {
            if newValue > 0 {
                defaults.set(newValue, forKey: "owesHistoryDeletion")
            } else {
                defaults.removeObject(forKey: "owesHistoryDeletion")
            }
        }
    }
    private var clearedThrough: Int? { owed > 1 ? owed - 1 : nil }
    @ObservationIgnored private(set) var expiry: Task<Void, Never>?
    public private(set) var updateFailures = 0
    public var recent = RecentDictations() {
        didSet { scheduleExpiry() }
    }
    public var totals = DailyTotals() {
        didSet { rebuildInsights() }
    }
    public private(set) var insights: InsightsSummary?
    private var insightsBuilt = Date.distantPast

    /// Turning saving off deletes files but keeps this session's list and counts until quit.
    public var keepHistory: Bool {
        didSet {
            guard keepHistory != oldValue else { return }
            defaults.set(keepHistory, forKey: "keepHistory")
            if keepHistory {
                saveDictation()
            } else {
                // Even if deleting fails: turning saving on again must not write the chats back,
                // or keep a file that can't be read.
                recent.dropOldChats()
                recent.didDeleteFile()
                sync()
            }
        }
    }

    private var savedChatAge: TimeInterval {
        defaults.integer(forKey: "chatHistoryDays") == 7
            ? RecentDictations.maxAge : RecentDictations.chatAgeDefault
    }

    public init(defaults: UserDefaults, folder: URL, automaticallyPrunes: Bool = true) {
        self.automaticallyPrunes = automaticallyPrunes
        self.defaults = defaults
        keepHistory = defaults.object(forKey: "keepHistory") as? Bool ?? true
        file = HistoryFile(url: folder.appendingPathComponent("history.json"))
        totalsFile = TotalsFile.Session(TotalsFile(url: folder.appendingPathComponent("totals.json")))
    }

    public func load() {
        guard keepHistory else {
            // Retry failed deletion on launch without reading history.
            if let clearedThrough { recent.forget(through: clearedThrough) }
            sync()
            return
        }
        recent = file.load(chatAge: savedChatAge) { updateFailures += 1 }
        if let clearedThrough {
            recent.dropOldChats()
            recent.forget(through: clearedThrough)
            // The counts on disk may be the cleared ones.
            totals = DailyTotals(backfilling: recent.entries)
            sync()
            return
        }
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
        if owed > 0 {
            recent.dropOldChats()
            sync()
        }
    }

    deinit { expiry?.cancel() }

    private func scheduleExpiry() {
        expiry?.cancel()
        guard automaticallyPrunes, let date = recent.nextExpiry else { return }
        expiry = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(max(0, date.timeIntervalSinceNow))) } catch { return }
            self?.prune()
        }
    }

    public func prune() {
        let before = recent
        recent.prune(now: .now)
        if updateFailures > 0 {
            sync()
        } else if recent != before {
            save()
        }
    }

    public func clear() {
        // A file that couldn't be read can hold higher IDs than this session's. The time in milliseconds is past
        // any of those, and what's said from here on is numbered after it.
        let last = max(recent.lastID, Int(Date.now.timeIntervalSince1970 * 1000))
        owed = last + 1
        recent.removeAll()
        recent.forget(through: last)
        totals = DailyTotals()
        sync(clearTotals: true)
    }

    /// Capture the current value after paste. Pruning, encoding and I/O run off the UI thread.
    public func save() {
        guard keepHistory, recent.recovery != .unreadable else { return }
        writer.schedule { [file, recent] in
            try file.save(recent)
        } onFailure: { [weak self] in
            self?.updateFailures += 1
            self?.log.error("couldn't save history")
        }
    }

    public func flush() async -> Bool {
        await writer.flush()
    }

    public func saveDictation() {
        guard keepHistory else { return }
        // Replacing the files is what finishes a Clear.
        if clearedThrough != nil { return sync() }
        save()
        saveTotals()
    }

    private func saveTotals() {
        do {
            try totalsFile.save(totals)
        } catch {
            log.error("couldn't save daily counts")
        }
    }

    public func refreshInsightsForToday() {
        if !Calendar.current.isDate(insightsBuilt, inSameDayAs: .now) { rebuildInsights() }
    }

    private func rebuildInsights() {
        insights = InsightsSummary(totals)
        insightsBuilt = .now
    }

    public func retry() { sync() }

    private func sync(clearTotals: Bool = false) {
        writer.invalidate()
        if !keepHistory { owed = max(owed, 1) }
        var historyDone = false, totalsDone = false
        // A failure deleting one file mustn't leave all the others on disk.
        var failed = false
        func update(_ action: () throws -> Void) {
            do { try action() } catch { failed = true }
        }
        update {
            if !keepHistory {
                try file.clear()
                historyDone = true
            } else if recent.recovery != .unreadable {
                // A retry may come after another dictation. Keep new entries on disk.
                try file.save(recent)
                historyDone = true
            }
        }
        update {
            if keepHistory && !clearTotals {
                try totalsFile.save(totals)
            } else {
                try totalsFile.clear()
            }
            totalsDone = true
        }
        // Both now hold only what came after the Clear.
        if historyDone, totalsDone { owed = min(owed, 1) }
        if owed > 0 {
            // How long the Assistant's drawings took.
            defaults.removeObject(forKey: "visualPacing.v1")
            update {
                try file.clearOldAssistantFiles()
                if historyDone, totalsDone { owed = 0 }
            }
        }
        if failed {
            updateFailures += 1
            log.error("couldn't update history")
        } else {
            updateFailures = 0
            log.info("history files updated")
        }
    }
}
