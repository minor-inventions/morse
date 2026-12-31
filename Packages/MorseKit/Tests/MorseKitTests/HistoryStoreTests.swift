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
}
