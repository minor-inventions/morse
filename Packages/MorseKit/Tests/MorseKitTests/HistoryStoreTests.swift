import Foundation
import Testing

@testable import MorseShell

@MainActor @Suite struct HistoryStoreTests {
    private let folder = TestFolder()
    private let suite = "MorseHistoryTests-\(UUID().uuidString)"
    @Test("A failed save retries with the latest entries")
    func failedSave() throws {
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let path = try folder.write("blocked")
        let store = HistoryStore(defaults: defaults, folder: path)
        store.recent.add("First", app: "")
        store.retry()
        #expect(store.updateFailures > 0)
        try FileManager.default.removeItem(at: path)
        store.recent.add("Second", app: "")
        store.prune()
        #expect(store.updateFailures == 0)
        let saved = HistoryFile(url: path.appendingPathComponent("history.json")).load()
        #expect(saved.entries.map(\.text) == ["Second", "First"])
    }

    @Test("Quitting saves the last dictation immediately and never brings back a cleared one")
    func pendingSave() async throws {
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = HistoryStore(defaults: defaults, folder: folder.url)
        let file = HistoryFile(url: folder.url.appendingPathComponent("history.json"))
        store.recent.add("Last", app: "Notes")
        store.save()
        #expect(await store.flush())
        #expect(file.load().entries.map(\.text) == ["Last"])

        store.recent.add("Next", app: "Notes")
        store.save()
        store.clear()
        #expect(await store.flush())
        #expect(!FileManager.default.fileExists(atPath: file.url.path))
    }

    @Test("An idle store prunes expired entries and saves the rest without a view")
    func idleExpiry() async throws {
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = HistoryStore(defaults: defaults, folder: folder.url)
        let file = HistoryFile(url: folder.url.appendingPathComponent("history.json"))
        let old = Date.now - RecentDictations.maxAge - 60
        store.recent.add("Expired", app: "", at: old)
        store.recent.add("Keep", app: "", at: old + 3600)
        try file.save(store.recent, now: old + 3600)
        let deadline = try #require(store.recent.nextExpiry)
        try #require(deadline <= Date.now)
        let expiry = try #require(store.expiry)
        await expiry.value
        #expect(store.recent.entries.map(\.text) == ["Keep"])
        #expect(await store.flush())
        #expect(file.load(now: old + 3600).entries.map(\.text) == ["Keep"])
    }

    @Test("Stopping retention removes every file, even with a write pending, and leaves the session visible")
    func stopSaving() async throws {
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = HistoryStore(defaults: defaults, folder: folder.url)
        store.load()
        store.recent.add("Draft", app: "Notes")
        store.totals = DailyTotals(backfilling: store.recent.entries)
        store.saveDictation()
        #expect(await store.flush())
        try folder.write("about-you.json")
        try folder.write("workflows.json")
        try folder.write("turns.jsonl")
        let files = Set(["history.json", "totals.json", "about-you.json", "workflows.json", "turns.jsonl"])
        #expect(Set(try FileManager.default.contentsOfDirectory(atPath: folder.url.path)) == files)

        store.recent.add("Next", app: "Notes")
        store.save()
        store.keepHistory = false
        store.saveDictation()
        #expect(await store.flush())
        #expect(store.recent.entries.map(\.text) == ["Next", "Draft"])
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.url.path).isEmpty)

        try folder.write("history.json", "unreadable")
        let reopened = HistoryStore(defaults: defaults, folder: folder.url)
        reopened.load()
        #expect(!reopened.keepHistory)
        #expect(reopened.recent.recovery == nil)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.url.path).isEmpty)
    }

    @Test("Retries leave unreadable files alone until the user explicitly clears them")
    func unreadable() throws {
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let history = try folder.write("history.json", "bad history")
        let totals = try folder.write("totals.json", "bad totals")
        let store = HistoryStore(defaults: defaults, folder: folder.url)
        store.load()
        store.recent.add("A fresh dictation", app: "Notes")
        store.totals = DailyTotals(backfilling: store.recent.entries)
        store.saveDictation()
        store.retry()
        #expect(try String(contentsOf: history, encoding: .utf8) == "bad history")
        #expect(try String(contentsOf: totals, encoding: .utf8) == "bad totals")

        store.clear()
        #expect(store.recent.recovery == nil)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.url.path).isEmpty)
        store.recent.add("After clearing", app: "Notes")
        store.totals = DailyTotals(backfilling: store.recent.entries)
        store.retry()
        #expect(HistoryFile(url: history).load().entries.map(\.text) == ["After clearing"])
        #expect(TotalsFile(url: totals).load() == store.totals)
    }

    // MARK: A Clear that couldn't delete

    private var history: HistoryFile { HistoryFile(url: folder.url.appendingPathComponent("history.json")) }
    private var totals: TotalsFile { TotalsFile(url: folder.url.appendingPathComponent("totals.json")) }

    /// Files can still be read, but not deleted or replaced.
    private func setLocked(_ locked: Bool) throws {
        try FileManager.default.setAttributes(
            [.posixPermissions: locked ? 0o500 : 0o700], ofItemAtPath: folder.url.path)
    }

    private func say(_ text: String, to store: HistoryStore, at date: Date = .now) {
        store.recent.add(text, app: "Notes", at: date)
        store.totals = DailyTotals(backfilling: store.recent.entries)
        store.saveDictation()
    }

    private func open(_ defaults: UserDefaults) -> HistoryStore {
        let store = HistoryStore(defaults: defaults, folder: folder.url)
        store.load()
        return store
    }

    /// Two saved dictations, then a Clear that can't delete them.
    private func failedClear(_ defaults: UserDefaults) async throws -> HistoryStore {
        let store = open(defaults)
        say("Old", to: store)
        say("Older", to: store, at: .now - 60)
        #expect(await store.flush())
        try setLocked(true)
        store.clear()
        #expect(store.updateFailures > 0)
        #expect(history.load().entries.count == 2, "still on disk")
        return store
    }

    @Test("A Clear that couldn't delete is finished at the next launch, counts too")
    func clearFinishesLater() async throws {
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        _ = try await failedClear(defaults)
        // Still can't be deleted: nothing comes back, and it's still owed.
        let blocked = open(defaults)
        #expect(blocked.recent.entries.isEmpty && blocked.totals.days.isEmpty)
        try setLocked(false)
        let relaunched = open(defaults)
        #expect(relaunched.recent.entries.isEmpty && relaunched.totals.days.isEmpty)
        #expect(history.load().entries.isEmpty && totals.load() == nil)
        // Paid off: later dictations are ordinary ones.
        say("New", to: relaunched)
        #expect(await relaunched.flush())
        #expect(open(defaults).recent.entries.map(\.text) == ["New"])
        #expect(open(defaults).totals == relaunched.totals)
    }

    @Test("What's said after a failed Clear is kept, even with the clock put back", arguments: [0.0, -86_400])
    func saidAfterClear(_ clock: TimeInterval) async throws {
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = try await failedClear(defaults)
        try setLocked(false)
        say("New", to: store, at: .now + clock)
        #expect(await store.flush())
        #expect(history.load().entries.map(\.text) == ["New"])
        let relaunched = open(defaults)
        #expect(relaunched.recent.entries.map(\.text) == ["New"])
        #expect(relaunched.totals == store.totals)
        #expect(await relaunched.flush())
        #expect(open(defaults).recent.entries.map(\.text) == ["New"])
    }

    @Test("What's said at a launch that still can't delete is kept once it can")
    func saidWhileStillBlocked() async throws {
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        _ = try await failedClear(defaults)
        let blocked = open(defaults)
        say("New", to: blocked)
        try setLocked(false)
        // Any save, not only a retry.
        blocked.save()
        #expect(await blocked.flush())
        #expect(open(defaults).recent.entries.map(\.text) == ["New"])
    }

    @Test("Clearing a file that can't be read or deleted doesn't bring it back once it can")
    func clearUnreadable() async throws {
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let first = open(defaults)
        say("Old", to: first)
        #expect(await first.flush())
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: folder.url.path)
        let store = open(defaults)
        #expect(store.recent.recovery == .unreadable)
        store.clear()
        #expect(store.updateFailures > 0)
        try setLocked(false)
        #expect(open(defaults).recent.entries.isEmpty)
        #expect(history.load().entries.isEmpty)
    }

    @Test("Turning history off and on after a failure doesn't count as a Clear")
    func offIsntClear() async throws {
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = open(defaults)
        say("Kept", to: store)
        #expect(await store.flush())
        try setLocked(true)
        store.keepHistory = false
        store.keepHistory = true
        _ = await store.flush()
        try setLocked(false)
        #expect(open(defaults).recent.entries.map(\.text) == ["Kept"])
    }
}
