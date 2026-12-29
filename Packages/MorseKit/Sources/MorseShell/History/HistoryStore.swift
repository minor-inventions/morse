import Foundation
import MorseCore
import MorseDo
import Observation

/// A single history switch covers the chat, dictations, daily counts, memory and remembered workflows.
@MainActor @Observable
public final class HistoryStore {
    private let defaults: UserDefaults
    private let file: HistoryFile
    private let memoryFile: AboutYouFile
    private let writer = HistoryWriter()
    private let pendingReply = LateWrite()
    private let automaticallyPrunes: Bool
    private let log = Log.make("app")
    @ObservationIgnored private var totalsFile: TotalsFile.Session
    @ObservationIgnored private var workflows: WorkflowLibrary
    @ObservationIgnored private var privateWorkflows = Workflows(privateChat: true)
    @ObservationIgnored private(set) var expiry: Task<Void, Never>?
    @ObservationIgnored public var onExpiry: (() -> Void)?
    public private(set) var updateFailures = 0
    public var recent = RecentDictations() {
        didSet { scheduleExpiry() }
    }
    public var aboutYou = AboutYou()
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
                aboutYou = AboutYou()
                sync()
            }
        }
    }

    public var keepsChatsForAWeek: Bool {
        get { recent.chatAge == RecentDictations.maxAge }
        set {
            defaults.set(newValue ? 7 : 30, forKey: "chatHistoryDays")
            recent.chatAge = savedChatAge
            save()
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
        memoryFile = AboutYouFile(url: folder.appendingPathComponent("about-you.json"))
        totalsFile = TotalsFile.Session(TotalsFile(url: folder.appendingPathComponent("totals.json")))
        workflows = WorkflowLibrary(folder: folder)
    }

    public func load() {
        guard keepHistory else {
            recent.chatAge = savedChatAge
            // Retry failed deletion on launch without reading history.
            sync()
            return
        }
        recent = file.load(chatAge: savedChatAge) { updateFailures += 1 }
        aboutYou = memoryFile.load()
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

    deinit { expiry?.cancel() }

    private func scheduleExpiry() {
        expiry?.cancel()
        guard automaticallyPrunes, let date = recent.nextExpiry else { return }
        expiry = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(max(0, date.timeIntervalSinceNow))) } catch { return }
            self?.prune()
            self?.onExpiry?()
        }
    }

    public func prune() {
        let before = recent.saved
        recent.prune(now: .now)
        if updateFailures > 0 {
            sync()
        } else if recent.saved != before {
            save()
        }
    }

    public func togglePrivateChat() {
        if recent.isPrivate {
            privateWorkflows = Workflows(privateChat: true)
            recent.endPrivateChat()
        } else {
            recent.startPrivateChat()
        }
        save()
    }

    public func workflow(_ text: String) -> Workflows.Result {
        recent.isPrivate ? privateWorkflows.handle(text) : workflows.handle(text, keepHistory: keepHistory)
    }

    public func clearChat() {
        recent.removeAssistant()
        if keepHistory && !recent.isPrivate { sync() }
    }

    public func clear() {
        recent.removeAll()
        totals = DailyTotals()
        aboutYou = AboutYou()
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

    /// The reply is visible immediately. Capture history after this event so a new take can start.
    public func record(_ ending: Chat.Request.Save) -> Chat.Recovery? {
        let recovery = ending.add(to: &recent)
        pendingReply.schedule { [weak self] in self?.save() }
        return recovery
    }

    public func flush() async -> Bool {
        pendingReply.flush()
        return await writer.flush()
    }

    public func saveDictation() {
        guard keepHistory else { return }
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

    public func saveMemory() {
        do {
            if keepHistory { try memoryFile.save(aboutYou) } else { try memoryFile.clear() }
        } catch {
            updateFailures += 1
            log.error("couldn't save memory")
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
        // A failure deleting one file mustn't leave all the others on disk.
        var failed = false
        func update(_ action: () throws -> Void) {
            do { try action() } catch { failed = true }
        }
        update {
            if !keepHistory {
                try file.clear()
                recent.didDeleteFile()
            } else if recent.recovery != .unreadable {
                // A retry may come after another dictation. Keep new entries on disk.
                try file.save(recent)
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
            if keepHistory { try memoryFile.save(aboutYou) } else { try memoryFile.clear() }
        }
        if !keepHistory || clearTotals || workflows.deletionPending {
            privateWorkflows = Workflows(privateChat: true)
            update { try workflows.clear() }
        }
        update { try file.clearOldTimings() }
        if failed {
            updateFailures += 1
            log.error("couldn't update history")
        } else {
            updateFailures = 0
            log.info("history files updated")
        }
    }
}
