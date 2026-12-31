import Foundation
import Testing

@testable import MorseShell

/// Earlier versions kept chats with the Assistant beside dictations in history.json.
@Suite("Old chats in history")
struct OldChatTests {
    private let folder = TestFolder()
    private let now = Date(timeIntervalSinceReferenceDate: 820_000_000)
    private let day: TimeInterval = 86_400
    private var url: URL { folder.url.appendingPathComponent("history.json") }
    private var file: HistoryFile { HistoryFile(url: url) }

    /// Rows as an earlier version wrote them, `age` days old.
    private func dictation(_ id: Int, _ text: String, age: Double = 0) -> String {
        """
        {"id":\(id),"text":"\(text)","app":"Notes","bundleID":"com.apple.Notes",\
        "date":\((now - age * day).timeIntervalSinceReferenceDate)}
        """
    }
    private func chat(_ id: Int, _ text: String, age: Double = 0) -> String {
        """
        {"id":\(id),"text":"\(text)","app":"","date":\((now - age * day).timeIntervalSinceReferenceDate),\
        "answer":"Sent it","steps":["Typing “A draft…”"],"fullTyping":{"0":"Typing “A private tail”"},\
        "interruption":"stopped","startsTask":true,"requestRoute":"newerRoute",\
        "corrections":[{"text":"Not that one","afterSteps":1}],"visual":{"flow":{"nodes":[1,2.5,null]},"on":true}}
        """
    }
    private func write(_ rows: String...) throws {
        try folder.write("history.json", "[" + rows.joined(separator: ",") + "]")
    }
    private func onDisk() throws -> String { try String(contentsOf: url, encoding: .utf8) }
    private func rows() throws -> [NSDictionary] {
        try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [NSDictionary])
    }

    @Test("Dictations beside chats, drawings and damaged rows are all read, and no chat is shown")
    func mixed() throws {
        try write(
            dictation(1, "First"), chat(2, "Reply to Ana"), "null", #"{"id":"broken","answer":"x"}"#,
            dictation(3, "Second", age: 1))
        let recent = file.load(now: now)
        #expect(recent.entries.map(\.text) == ["First", "Second"])
        #expect(recent.recovery == .partial)
        #expect(HistorySearch(recent, query: "Ana").days.isEmpty)
        #expect(HistorySearch.apps(in: recent).map(\.id) == ["com.apple.Notes"])
    }

    @Test("A file of only chats is readable, not damaged")
    func onlyChats() throws {
        try write(chat(1, "Reply to Ana"))
        let recent = file.load(now: now)
        #expect(recent.entries.isEmpty && recent.recovery == nil)
    }

    @Test("Opening Morse changes nothing on disk, and the next dictation keeps each chat exactly as written")
    func untouched() throws {
        try write(dictation(1, "First"), chat(2, "Reply to Ana", age: 1))
        let before = try onDisk(), chatBefore = try #require(try rows().last)
        var recent = file.load(now: now)
        #expect(try onDisk() == before)
        recent.add("New", app: "Notes", at: now + 1)
        #expect(recent.entries.first?.id == 3)
        try file.save(recent, now: now + 1)
        let after = try rows()
        #expect(after.count == 3 && after.last == chatBefore)
        #expect(file.load(now: now + 2) == recent)
    }

    @Test("Chats leave after 30 days, or 7 when that was chosen, and what they typed after 7")
    func ages() throws {
        try write(dictation(1, "Old", age: 8), dictation(2, "New"), chat(3, "Reply to Ana", age: 8))
        #expect(file.load(now: now).entries.map(\.text) == ["New"])
        #expect(try onDisk().contains("Reply to Ana") && onDisk().contains("Sent it"))
        #expect(try !onDisk().contains("private tail") && !onDisk().contains("A draft"))
        #expect(try !onDisk().contains("Old"))

        #expect(file.load(now: now + 6 * day, chatAge: RecentDictations.chatAgeDefault).entries.count == 1)
        #expect(try onDisk().contains("Reply to Ana"))
        _ = file.load(now: now, chatAge: RecentDictations.maxAge)
        #expect(try !onDisk().contains("Reply to Ana") && onDisk().contains("New"))

        try write(chat(3, "Reply to Ana", age: 31))
        #expect(file.load(now: now).entries.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    @Test("Morse wakes to remove a chat even when there is never another dictation")
    func wakes() throws {
        try write(chat(1, "Reply to Ana"))
        var recent = file.load(now: now)
        #expect(recent.nextExpiry == now + RecentDictations.maxAge + 1)
        recent.prune(now: now + RecentDictations.maxAge + 1)
        #expect(recent.nextExpiry == now + RecentDictations.chatAgeDefault + 1)
        recent.prune(now: now + RecentDictations.chatAgeDefault + 1)
        #expect(recent.nextExpiry == nil)
    }

    @Test("Many dictations don't push chats out, or the other way round")
    func separateLimits() throws {
        try write(chat(1, "Reply to Ana"))
        var recent = file.load(now: now)
        for _ in 0...RecentDictations.limit { recent.add("Hi", app: "", at: now + 1) }
        #expect(recent.entries.count == RecentDictations.limit && recent.oldChats.count == 1)
    }

    @Test("A failed expiry is reported, and a retry removes the typed text")
    func retryExpiry() throws {
        try write(dictation(1, "New"), chat(2, "Reply to Ana", age: 8))
        let manager = FileManager.default
        try manager.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder.url.path)
        defer { try? manager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.url.path) }
        var failed = false
        let recent = file.load(now: now) { failed = true }
        #expect(failed && recent.entries.map(\.text) == ["New"])
        #expect(try onDisk().contains("private tail"))
        try manager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.url.path)
        try file.save(recent, now: now)
        #expect(try !onDisk().contains("private tail") && onDisk().contains("Reply to Ana"))
    }
}

@MainActor @Suite("The Assistant's old files") struct OldAssistantFilesTests {
    private let folder = TestFolder()
    private let suite = "MorseOldFiles-\(UUID().uuidString)"
    private let old = [
        "about-you.json", "agent-steps.jsonl", "agent-steps.jsonl.old", "turns.jsonl", "workflows.json",
    ]

    /// How long drawings took, which earlier versions kept in preferences.
    private static let pacing = "visualPacing.v1"

    private func store(_ defaults: UserDefaults) throws -> HistoryStore {
        let date = Date.now.timeIntervalSinceReferenceDate - 8 * 86_400
        try folder.write(
            "history.json",
            """
            [{"id":1,"text":"Dictated","app":"Notes","date":\(Date.now.timeIntervalSinceReferenceDate)},
             {"id":2,"text":"Asked","app":"","date":\(date),"answer":"Answered"}]
            """)
        for name in old { try folder.write(name, "kept") }
        defaults.set(["draw": [1.5]], forKey: Self.pacing)
        let store = HistoryStore(defaults: defaults, folder: folder.url)
        store.load()
        return store
    }
    /// History with a chat from today, typing details and all, and one dictation.
    private func recent(_ defaults: UserDefaults) throws -> HistoryStore {
        let date = Date.now.timeIntervalSinceReferenceDate
        try folder.write(
            "history.json",
            """
            [{"id":1,"text":"Dictated","app":"Notes","date":\(date)},
             {"id":2,"text":"Asked","app":"","date":\(date),"answer":"Answered","steps":["Typing “A draft…”"],
              "fullTyping":{"0":"Typing “A private tail”"}}]
            """)
        let store = HistoryStore(defaults: defaults, folder: folder.url)
        store.load()
        #expect(store.recent.oldChats.count == 1)
        return store
    }
    private func onDisk() throws -> String {
        try String(contentsOf: folder.url.appendingPathComponent("history.json"), encoding: .utf8)
    }

    /// Nothing of the chat is on disk or comes back in a new session. The dictation does.
    private func expectOnlyDictation(_ store: HistoryStore, _ defaults: UserDefaults) async throws {
        #expect(await store.flush())
        for text in ["Asked", "Answered", "draft", "private tail"] { #expect(try !onDisk().contains(text), "\(text)") }
        let reopened = HistoryStore(defaults: defaults, folder: folder.url)
        reopened.load()
        #expect(reopened.recent.entries.map(\.text) == ["Dictated"] && reopened.recent.oldChats.isEmpty)
        #expect(reopened.totals.days.map(\.dictations) == [1])
    }

    @Test("Turning history off, then on again, keeps this session's dictations and never writes a chat back")
    func offAndOn() async throws {
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = try recent(defaults)
        store.keepHistory = false
        #expect(store.recent.entries.map(\.text) == ["Dictated"] && store.totals.days.map(\.dictations) == [1])
        #expect(try files().isEmpty)
        store.keepHistory = true
        try await expectOnlyDictation(store, defaults)
    }

    @Test("A chat whose file couldn't be deleted goes with the retry", arguments: [true, false])
    func failedDeletion(backOn: Bool) async throws {
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = try recent(defaults)
        let manager = FileManager.default
        try manager.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder.url.path)
        defer { try? manager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.url.path) }
        store.keepHistory = false
        #expect(store.updateFailures == 1)
        #expect(try onDisk().contains("private tail"))
        #expect(store.recent.entries.map(\.text) == ["Dictated"] && store.recent.oldChats.isEmpty)
        try manager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.url.path)
        if backOn {
            store.keepHistory = true
            try await expectOnlyDictation(store, defaults)
        } else {
            store.retry()
            #expect(try store.updateFailures == 0 && files().isEmpty)
        }
    }

    private func setWritable(_ writable: Bool) throws {
        try FileManager.default.setAttributes(
            [.posixPermissions: writable ? 0o700 : 0o500], ofItemAtPath: folder.url.path)
    }

    /// Morse opened again, one more dictation, and nothing left of the chat or the other old files.
    private func expectGoneAfterRelaunch(_ defaults: UserDefaults, keeping said: [String]) async throws {
        let next = HistoryStore(defaults: defaults, folder: folder.url)
        next.load()
        #expect(next.recent.entries.map(\.text) == said && next.recent.oldChats.isEmpty)
        #expect(next.updateFailures == 0)
        next.recent.add("Next", app: "Notes")
        next.saveDictation()
        #expect(await next.flush())
        for text in ["Asked", "Answered", "draft", "private tail"] { #expect(try !onDisk().contains(text), "\(text)") }
        #expect(
            HistoryFile(url: folder.url.appendingPathComponent("history.json")).load().entries.count == said.count + 1)
        #expect(try Set(files()).isDisjoint(with: old))
    }

    @Test("Off, on and a retry that all fail: the next launch still finishes deleting the chats")
    func failedThenRelaunched() async throws {
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = try recent(defaults)
        for name in old { try folder.write(name, "kept") }
        try setWritable(false)
        defer { try? setWritable(true) }
        store.keepHistory = false
        store.keepHistory = true
        store.retry()
        #expect(store.updateFailures > 0)
        _ = await store.flush()
        #expect(try onDisk().contains("Asked"))
        #expect(store.recent.entries.map(\.text) == ["Dictated"] && store.totals.days.map(\.dictations) == [1])
        try setWritable(true)
        try await expectGoneAfterRelaunch(defaults, keeping: ["Dictated"])
        // Only the once: a launch after that has nothing left to delete.
        try folder.write("turns.jsonl", "newer")
        HistoryStore(defaults: defaults, folder: folder.url).load()
        #expect(try files().contains("turns.jsonl"))
    }

    @Test("A history file that can't be read at that launch is left alone, and its chats go once it can")
    func unreadableAtRelaunch() async throws {
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = try recent(defaults)
        let saved = try onDisk()
        try setWritable(false)
        defer { try? setWritable(true) }
        store.keepHistory = false
        store.keepHistory = true
        _ = await store.flush()
        try setWritable(true)
        try folder.write("history.json", "damaged")
        let next = HistoryStore(defaults: defaults, folder: folder.url)
        next.load()
        #expect(next.recent.recovery == .unreadable)
        #expect(try onDisk() == "damaged")
        try folder.write("history.json", saved)
        try await expectGoneAfterRelaunch(defaults, keeping: ["Dictated"])
    }

    @Test("Turning history off gives up an unreadable file, so a later retry really replaces it")
    func unreadableThenOff() async throws {
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        _ = try recent(defaults)
        let saved = try onDisk()
        try folder.write("history.json", String(saved.dropLast()))
        let store = HistoryStore(defaults: defaults, folder: folder.url)
        store.load()
        #expect(store.recent.recovery == .unreadable)
        store.recent.add("Said since", app: "Notes")
        try setWritable(false)
        defer { try? setWritable(true) }
        store.keepHistory = false
        #expect(store.updateFailures > 0)
        try setWritable(true)
        store.keepHistory = true
        store.retry()
        #expect(store.updateFailures == 0)
        #expect(await store.flush())
        #expect(try !onDisk().contains("Asked"))
        try await expectGoneAfterRelaunch(defaults, keeping: ["Said since"])
    }

    private func files() throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: folder.url.path).sorted()
    }

    @Test("Upgrading keeps them. Clearing all history deletes them")
    func clear() async throws {
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = try store(defaults)
        #expect(store.recent.entries.map(\.text) == ["Dictated"])
        store.recent.add("Next", app: "Notes")
        store.saveDictation()
        #expect(await store.flush())
        #expect(Set(try files()).isSuperset(of: old))
        #expect(defaults.object(forKey: Self.pacing) != nil)
        #expect(
            try String(contentsOf: folder.url.appendingPathComponent("history.json"), encoding: .utf8).contains("Asked")
        )
        store.clear()
        #expect(await store.flush())
        #expect(try files().isEmpty)
        #expect(defaults.object(forKey: Self.pacing) == nil)
    }

    @Test("Turning history off deletes them")
    func off() async throws {
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = try store(defaults)
        store.keepHistory = false
        #expect(await store.flush())
        #expect(try files().isEmpty)
        #expect(defaults.object(forKey: Self.pacing) == nil)
    }

    @Test("Opening Morse with history already off deletes them")
    func alreadyOff() throws {
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(false, forKey: "keepHistory")
        #expect(try store(defaults).recent.entries.isEmpty)
        #expect(try files().isEmpty)
        #expect(defaults.object(forKey: Self.pacing) == nil)
    }

    @Test("Chats kept for a week by choice still are")
    func week() async throws {
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(7, forKey: "chatHistoryDays")
        let store = try store(defaults)
        #expect(store.recent.oldChats.isEmpty && store.recent.entries.count == 1)
        #expect(await store.flush())
    }
}
