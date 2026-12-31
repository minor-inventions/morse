import Foundation
import MorseCore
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

    @Test("A second Clear also clears what was said since the first")
    func twice() async throws {
        try await with { defaults in
            let store = try await saved(defaults)
            try setLocked(true)
            store.clear()
            try setLocked(false)
            say("Between", to: store)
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

    @Test("Once the counts can be saved again they survive, though the dictations are still stuck")
    func totalsFreed() async throws {
        try await with { defaults in
            let store = try await saved(defaults)
            for name in ["history.json", "totals.json"] { try setStuck(name, true) }
            store.clear()
            try setStuck("totals.json", false)
            say("New", 7, to: store)
            _ = await store.flush()
            let relaunched = open(defaults)
            #expect(texts(relaunched).isEmpty)
            #expect(relaunched.totals.days.map(\.seconds) == [7] && relaunched.totals == store.totals)
        }
    }

    /// Holds a save where it has replaced the file and is about to say so, until the main thread says what's
    /// owed. Not for long: a Clear that waits for the save never will.
    private final class HeldDefaults: UserDefaults {
        nonisolated(unsafe) var replaced: (() -> Void)?
        let arrived = DispatchSemaphore(value: 0), owed = DispatchSemaphore(value: 0)
        override func integer(forKey key: String) -> Int {
            if key == HistoryClearTests.owed, !Thread.isMainThread, let replaced {
                self.replaced = nil
                replaced()
                arrived.signal()
                _ = owed.wait(timeout: .now() + 1)
            }
            return super.integer(forKey: key)
        }
        override func set(_ value: Int, forKey key: String) {
            super.set(value, forKey: key)
            if key == HistoryClearTests.owed, Thread.isMainThread { owed.signal() }
        }
        func forget() { while owed.wait(timeout: .now()) == .success {} }
        func waitForSave() -> Bool { arrived.wait(timeout: .now() + 10) == .success }
    }

    @Test("A save already going when Clear starts can't pass for one made after it")
    func oldWrite() async throws {
        let defaults = try #require(HeldDefaults(suiteName: suite))
        try await with(defaults) { _ in
            let store = try await saved(defaults)
            try setLocked(true)
            store.clear()
            try setLocked(false)
            defaults.forget()
            store.recent.add("Between", app: "Notes")
            defaults.replaced = { try? setStuck("history.json", true) }
            store.save()
            try #require(defaults.waitForSave())
            store.clear()
            #expect(store.updateFailures > 0)
            #expect(history.load().entries.map(\.text) == ["Between"], "still on disk")
            #expect(texts(open(defaults)).isEmpty)
        }
    }

    /// In a process of its own: a frozen main thread can't fail a test, or let the others run.
    @Test("Clear and Retry don't freeze while a save says it's done, with the pill watching settings")
    func noFreeze() async {
        await #expect(processExitsWith: .success) {
            DispatchQueue.global().asyncAfter(deadline: .now() + 10) { exit(EXIT_FAILURE) }
            try await HistoryClearTests().overlap()
        }
    }

    private func overlap() async throws {
        try await with { defaults in
            var changes = 0
            let watching = defaults.onChange { changes += 1 }
            defer { NotificationCenter.default.removeObserver(watching) }
            for again in [{ $0.clear() }, { $0.retry() }] as [(HistoryStore) -> Void] {
                let store = open(defaults)
                say("Old", to: store)
                guard await store.flush() else { throw CocoaError(.fileWriteUnknown) }
                try setLocked(true)
                store.clear()
                try setLocked(false)
                let before = try id()
                store.recent.add("New", app: "Notes")
                store.save()
                // The main thread stays busy, so the save is still saying it's done, or about to.
                while try id() == before {}
                again(store)
            }
            await Task.yield()
            for _ in 0..<100 where changes == 0 { await Task.yield() }
            guard changes > 0 else { throw CocoaError(.featureUnsupported) }
        }
    }

    private func id() throws -> Int? {
        try FileManager.default.attributesOfItem(atPath: history.url.path)[.systemFileNumber] as? Int
    }

    // MARK: Morse Dev importing Morse's settings and files

    private func adopt(_ owed: Any, into defaults: UserDefaults, to: TestFolder) -> AppIdentity.Adopted? {
        AppIdentity.dev.adoptRelease(
            [Self.owed: owed, "other": 1], into: defaults, environment: ["MORSE_IMPORT_RELEASE": "1"],
            from: folder.url, to: to.url)
    }

    @Test("Importing what Morse still owes never deletes Morse Dev's own history", arguments: [2, 4, 6, 7])
    func importKeepsOwn(_ owed: Int) async throws {
        try await with { defaults in
            let dev = TestFolder()
            let own = HistoryStore(defaults: defaults, folder: dev.url)
            say("Dev's own", 9, to: own)
            #expect(await own.flush())
            for name in ["history.json", "totals.json"] { try folder.write(name, "[]") }
            #expect(adopt(owed, into: defaults, to: dev) == .init(settings: 1, files: []))
            let relaunched = HistoryStore(defaults: defaults, folder: dev.url)
            relaunched.load()
            #expect(texts(relaunched) == ["Dev's own"] && relaunched.totals == own.totals)
        }
    }

    @Test(
        "Morse Dev doesn't import a file Morse still owes",
        arguments: [
            (2, ["totals.json"]), (4, ["history.json"]), (5, ["history.json"]), (6, []), (7, []),
        ] as [(Int, [String])])
    func importSkipsOwed(_ owed: Int, _ files: [String]) async throws {
        try await with { defaults in
            let dev = TestFolder()
            for name in ["history.json", "totals.json"] { try folder.write(name, "[]") }
            #expect(adopt(owed, into: defaults, to: dev) == .init(settings: 1, files: files))
            #expect(defaults.object(forKey: Self.owed) == nil)
        }
    }

    @Test("Owing only the Assistant's files, both are imported with the note to drop its chats")
    func importAssistantOnly() async throws {
        for owed in [true, 1] as [Any] {
            try await with { defaults in
                let dev = TestFolder()
                for name in ["history.json", "totals.json"] { try folder.write(name, "[]") }
                #expect(
                    adopt(owed, into: defaults, to: dev) == .init(settings: 2, files: ["history.json", "totals.json"]))
                #expect(defaults.integer(forKey: Self.owed) == 1)
            }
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
