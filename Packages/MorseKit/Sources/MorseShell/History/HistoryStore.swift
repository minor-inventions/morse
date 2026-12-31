import Foundation
import MorseCore
import Observation
import Synchronization

/// Which files may still hold what the user asked to delete. Saved, so no later launch reads one before it's gone.
private final class OwedDeletions: Sendable {
    /// The Assistant's files, and its chats in history.json. What `true` from earlier versions reads as.
    static let assistant = 1
    static let history = 2, totals = 4
    // UserDefaults is thread-safe. The lock keeps one change from undoing another.
    private nonisolated(unsafe) let defaults: UserDefaults
    private let lock = Mutex(())

    init(_ defaults: UserDefaults) { self.defaults = defaults }

    var files: Int { defaults.integer(forKey: "owesHistoryDeletion") }
    func has(_ file: Int) -> Bool { files & file != 0 }
    func add(_ more: Int) { lock.withLock { _ in defaults.set(files | more, forKey: "owesHistoryDeletion") } }
    func settle(_ file: Int) {
        lock.withLock { _ in if has(file) { defaults.set(files & ~file, forKey: "owesHistoryDeletion") } }
    }
}

/// A single history switch covers dictations and daily counts.
@MainActor @Observable
public final class HistoryStore {
    private let defaults: UserDefaults
    private let file: HistoryFile
    private let writer = HistoryWriter()
    private let automaticallyPrunes: Bool
    private let log = Log.make("app")
    @ObservationIgnored private var totalsFile: TotalsFile.Session
    private let owed: OwedDeletions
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
        owed = OwedDeletions(defaults)
        keepHistory = defaults.object(forKey: "keepHistory") as? Bool ?? true
        file = HistoryFile(url: folder.appendingPathComponent("history.json"))
        totalsFile = TotalsFile.Session(TotalsFile(url: folder.appendingPathComponent("totals.json")))
    }

    public func load() {
        guard keepHistory else {
            // Retry failed deletion on launch without reading history.
            sync()
            return
        }
        if !owed.has(OwedDeletions.history) {
            recent = file.load(chatAge: savedChatAge) { updateFailures += 1 }
        }
        do {
            if owed.has(OwedDeletions.totals) {
                totals = DailyTotals(backfilling: recent.entries)
            } else if let saved = try totalsFile.load() {
                totals = saved
            } else {
                totals = DailyTotals(backfilling: recent.entries)
                if !totals.days.isEmpty { saveTotals() }
            }
        } catch {
            totals = DailyTotals(backfilling: recent.entries)
            log.error("couldn't read daily counts, keeping counts in memory")
        }
        if owed.files != 0 {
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
        // First let a save already going finish: it holds what's being cleared, and mustn't settle this.
        writer.invalidate()
        owed.add(OwedDeletions.assistant | OwedDeletions.history | OwedDeletions.totals)
        recent.removeAll()
        totals = DailyTotals()
        sync(clearTotals: true)
    }

    /// Capture the current value after paste. Pruning, encoding and I/O run off the UI thread.
    public func save() {
        guard keepHistory, recent.recovery != .unreadable else { return }
        writer.schedule { [file, recent, owed] in
            try file.save(recent)
            // Here, not back on the main actor: Morse may quit as soon as this is written.
            owed.settle(OwedDeletions.history)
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
        save()
        saveTotals()
    }

    private func saveTotals() {
        do {
            try totalsFile.save(totals)
            owed.settle(OwedDeletions.totals)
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
        if !keepHistory { owed.add(OwedDeletions.assistant) }
        var historyDone = false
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
            owed.settle(OwedDeletions.totals)
        }
        if owed.has(OwedDeletions.assistant) {
            // How long the Assistant's drawings took.
            defaults.removeObject(forKey: "visualPacing.v1")
            update {
                try file.clearOldAssistantFiles()
                // Chats in a history.json that's owed too are never read again.
                if historyDone || owed.has(OwedDeletions.history) { owed.settle(OwedDeletions.assistant) }
            }
        }
        if historyDone { owed.settle(OwedDeletions.history) }
        if failed {
            updateFailures += 1
            log.error("couldn't update history")
        } else {
            updateFailures = 0
            log.info("history files updated")
        }
    }
}
