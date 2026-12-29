import Foundation
import Testing

@testable import MorseShell

@MainActor @Suite struct HistoryStoreTests {
    private let folder = TestFolder()
    private let suite = "MorseHistoryTests-\(UUID().uuidString)"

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
        _ = store.aboutYou.apply(.init(added: [.init(text: "Prefers lists")]))
        store.saveMemory()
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
        #expect(store.aboutYou.facts.isEmpty)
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

    @Test("Clearing a private chat never removes or replaces the regular chat")
    func privateChat() async throws {
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = HistoryStore(defaults: defaults, folder: folder.url)
        store.load()
        store.recent.add("Regular", app: "Notes", answer: "Answer")
        store.togglePrivateChat()
        store.recent.add("Private", app: "Notes", answer: "Answer")
        store.save()
        #expect(await store.flush())
        let file = HistoryFile(url: folder.url.appendingPathComponent("history.json"))
        #expect(file.load().entries.map(\.text) == ["Regular"])
        store.clearChat()
        #expect(store.recent.entries.isEmpty)
        store.togglePrivateChat()
        #expect(await store.flush())
        #expect(store.recent.entries.map(\.text) == ["Regular"])
        #expect(file.load().entries.map(\.text) == ["Regular"])
    }
}
