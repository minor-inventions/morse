import Foundation
import Testing

@testable import MorseShell

/// A Clear that couldn't delete everything: what was cleared never comes back, and what's said since stays.
@MainActor @Suite struct HistoryClearTests {
    private let folder = TestFolder()
    private let suite = "MorseHistoryClearTests-\(UUID().uuidString)"
    private nonisolated static let owed = "owesHistoryDeletion"

    private var history: HistoryFile { HistoryFile(url: folder.url.appendingPathComponent("history.json")) }
    private var totals: TotalsFile { TotalsFile(url: folder.url.appendingPathComponent("totals.json")) }

    /// Preferences of the test's own. Ends with the files deletable and those gone.
    private func with(_ defaults: UserDefaults? = nil, _ test: @MainActor (UserDefaults) async throws -> Void)
        async throws
    {
        let defaults = try #require(defaults ?? UserDefaults(suiteName: suite))
        defer {
            try? setLocked(false)
            for name in ["history.json", "totals.json"] { try? setStuck(name, false) }
            defaults.removePersistentDomain(forName: suite)
        }
        try await test(defaults)
    }

    /// Files can still be read, but not deleted or replaced.
    private func setLocked(_ locked: Bool) throws {
        try FileManager.default.setAttributes(
            [.posixPermissions: locked ? 0o500 : 0o700], ofItemAtPath: folder.url.path)
    }

    /// The same for one file.
    private func setStuck(_ name: String, _ stuck: Bool) throws {
        try FileManager.default.setAttributes(
            [.immutable: stuck], ofItemAtPath: folder.url.appendingPathComponent(name).path)
    }

    private func open(_ defaults: UserDefaults) -> HistoryStore {
        let store = HistoryStore(defaults: defaults, folder: folder.url)
        store.load()
        return store
    }

    /// A dictation that took `seconds`, saved as the app does.
    private func say(_ text: String, _ seconds: Double = 5, to store: HistoryStore, at date: Date = .now) {
        store.recent.add(text, app: "Notes", at: date)
        store.totals.add(
            .init(text: text, seconds: seconds, changes: [], bundleID: nil, secureInput: false, passwordField: false),
            at: date)
        store.saveDictation()
    }

    /// One saved dictation, ready to clear.
    private func saved(_ defaults: UserDefaults) async throws -> HistoryStore {
        let store = open(defaults)
        say("Old words here", 60, to: store)
        #expect(await store.flush())
        #expect(history.load().entries.count == 1 && totals.load()?.days.first?.seconds == 60)
        return store
    }

    private func texts(_ store: HistoryStore) -> [String] { store.recent.entries.map(\.text) }

    @Test("Nothing cleared comes back at later launches, and the deletion finishes at the first that can")
    func finishesLater() async throws {
        try await with { defaults in
            let store = try await saved(defaults)
            try setLocked(true)
            store.clear()
            #expect(store.updateFailures > 0)
            _ = await store.flush()
            let blocked = open(defaults)
            #expect(texts(blocked).isEmpty && blocked.totals.days.isEmpty)
            #expect(history.load().entries.count == 1, "still on disk")
            try setLocked(false)
            let relaunched = open(defaults)
            #expect(texts(relaunched).isEmpty && relaunched.totals.days.isEmpty)
            #expect(try FileManager.default.contentsOfDirectory(atPath: folder.url.path).isEmpty)
            #expect(defaults.integer(forKey: Self.owed) == 0)
        }
    }

    @Test("With only the dictations stuck, the counts since Clear are kept, time and all")
    func historyStuck() async throws {
        try await with { defaults in
            let store = try await saved(defaults)
            try setStuck("history.json", true)
            store.clear()
            say("New", 7, to: store)
            #expect(await !store.flush())
            for unstuck in [false, true] {
                if unstuck { try setStuck("history.json", false) }
                let relaunched = open(defaults)
                #expect(texts(relaunched).isEmpty)
                #expect(relaunched.totals.days.map(\.seconds) == [7] && relaunched.totals == store.totals)
                #expect(totals.load() == store.totals)
            }
            #expect(history.load().entries.isEmpty)
            #expect(defaults.integer(forKey: Self.owed) == 0)
        }
    }

    @Test("With only the counts stuck, dictations since Clear are kept and counted again")
    func totalsStuck() async throws {
        try await with { defaults in
            let store = try await saved(defaults)
            try setStuck("totals.json", true)
            store.clear()
            say("New", 7, to: store)
            #expect(await store.flush())
            for unstuck in [false, true] {
                if unstuck { try setStuck("totals.json", false) }
                let relaunched = open(defaults)
                #expect(texts(relaunched) == ["New"])
                #expect(relaunched.totals == DailyTotals(backfilling: relaunched.recent.entries))
                #expect(relaunched.totals.days.map(\.words) == [1])
            }
            #expect(totals.load()?.days.map(\.words) == [1])
            #expect(defaults.integer(forKey: Self.owed) == 0)
        }
    }

    @Test(
        "Quitting while a dictation since Clear can't be saved says so, and Retry keeps it", arguments: [false, true])
    func quitting(relaunchedFirst: Bool) async throws {
        try await with { defaults in
            var store = try await saved(defaults)
            try setLocked(true)
            store.clear()
            if relaunchedFirst { store = open(defaults) }
            say("New", to: store)
            #expect(await !store.flush())
            try setLocked(false)
            // What Retry does as Morse quits.
            store.save()
            #expect(await store.flush())
            let relaunched = open(defaults)
            #expect(texts(relaunched) == ["New"] && relaunched.totals.days.map(\.words) == [1])
        }
    }

    @Test("A second Clear with the clock moved back clears what came between")
    func twice() async throws {
        try await with { defaults in
            let store = try await saved(defaults)
            try setLocked(true)
            store.clear()
            try setLocked(false)
            // From before the first Clear, as far as the clock knows.
            say("Between", to: store, at: .now - 86_400)
            #expect(await store.flush())
            #expect(texts(open(defaults)) == ["Between"])
            try setLocked(true)
            store.clear()
            #expect(texts(open(defaults)).isEmpty)
            try setLocked(false)
            let relaunched = open(defaults)
            #expect(texts(relaunched).isEmpty && relaunched.totals.days.isEmpty)
        }
    }

    /// Runs `whenOwed` as Clear records what it's about to delete.
    private final class WatchedDefaults: UserDefaults {
        nonisolated(unsafe) var whenOwed: () -> Void = {}
        override func set(_ value: Any?, forKey key: String) {
            if key == HistoryClearTests.owed { whenOwed() }
            super.set(value, forKey: key)
        }
        override func set(_ value: Int, forKey key: String) {
            if key == HistoryClearTests.owed { whenOwed() }
            super.set(value, forKey: key)
        }
        override func set(_ value: Bool, forKey key: String) {
            if key == HistoryClearTests.owed { whenOwed() }
            super.set(value, forKey: key)
        }
    }

    @Test("A save already going when Clear starts can't pass for one made after it")
    func oldWrite() async throws {
        let defaults = try #require(WatchedDefaults(suiteName: suite))
        try await with(defaults) { _ in
            let store = try await saved(defaults)
            store.recent.add(String(repeating: "Long ", count: 8_000_000), app: "Notes")
            store.save()
            let names = { (try? FileManager.default.contentsOfDirectory(atPath: folder.url.path)) ?? [] }
            let size = { (try? history.url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0 }
            // Its temporary file is there: the write is out.
            while size() < 1_000_000, !names().contains(where: { $0.hasPrefix(".morse-") }) { await Task.yield() }
            var landed: Bool?
            defaults.whenOwed = {
                guard landed == nil else { return }
                landed = size() > 1_000_000
                try? setStuck("history.json", true)
            }
            store.clear()
            #expect(landed == true, "it finished before Clear said what's owed")
            #expect(store.updateFailures > 0)
            #expect(await store.flush())
            #expect(texts(open(defaults)).isEmpty)
        }
    }

    @Test("What an earlier version still owed is the Assistant's files alone")
    func earlierVersion() async throws {
        try await with { defaults in
            let store = try await saved(defaults)
            try folder.write("turns.jsonl")
            defaults.set(true, forKey: Self.owed)
            let updated = open(defaults)
            #expect(texts(updated) == ["Old words here"] && updated.totals == store.totals)
            #expect(try FileManager.default.contentsOfDirectory(atPath: folder.url.path).count == 2)
            #expect(defaults.integer(forKey: Self.owed) == 0)
        }
    }
}
