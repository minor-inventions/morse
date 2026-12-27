import Foundation
import MorseCore
import Testing

@testable import MorseShell

@Suite("History on disk")
struct HistoryFileTests {
    let nine = Date(timeIntervalSince1970: 1_800_000_000)

    private let folder = TestFolder()
    private var file: HistoryFile { HistoryFile(url: folder.url.appendingPathComponent("Morse/history.json")) }

    @Test("Chat keeps real interruptions across relaunch without guessing from old reply text")
    func activityHistory() throws {
        var history = RecentDictations()
        history.add("Read text", app: "", at: nine, answer: "Task failed", steps: [])
        history.add(
            "Send", app: "", at: nine + 1, answer: "Offline", steps: ["Going ahead: Send"], interruption: .failed)
        history.add("Draft", app: "", at: nine + 2, answer: "Cancelled", steps: [], interruption: .stopped)
        try file.save(history, now: nine + 3)
        let turns = Chat.turns(history: file.load(now: nine + 4).entries)
        #expect(turns.map { $0.status(during: nil) } == [nil, .failed, .stopped])
        let failed = try #require(turns.first { $0.request == "Send" })
        #expect(failed.segments(above: nil).first?.countdownLabels == ["Send"])
    }

    @Test("What's saved comes back after a relaunch")
    func roundTrip() throws {
        var recent = RecentDictations()
        recent.add("Thanks Sam, that works for me.", app: "Mail", bundleID: "com.apple.mail", at: nine)
        recent.add("Ship it.", app: "Slack", at: nine + 60)
        try file.save(recent, now: nine + 60)
        #expect(file.load(now: nine + 120) == recent)
    }

    @Test("Typed text is removed after a week, with the chat, with all history, and at the limit")
    func typingRetention() throws {
        var recent = RecentDictations()
        let full = "Typing “A draft with a private tail”"
        recent.add("Reply", app: "Mail", at: nine, steps: ["Typing “A draft…”"], fullTyping: [0: full])
        recent.add("Keep this", app: "Notes", at: nine + 1)
        try file.save(recent, now: nine + 60)
        #expect(file.load(now: nine + 2).entries.last?.fullTyping == [0: full])
        #expect(file.load(now: nine + RecentDictations.maxAge + 1).entries.allSatisfy { $0.fullTyping == nil })
        let onDisk = try JSONDecoder().decode([RecentDictations.Entry].self, from: Data(contentsOf: file.url))
        #expect(onDisk.map(\.text) == ["Keep this", "Reply"])
        #expect(onDisk.last?.steps == [])
        #expect(try !String(contentsOf: file.url, encoding: .utf8).contains("private tail"))
        try file.save(recent, now: nine + 60)
        var cleared = recent
        cleared.removeAssistant()
        try file.save(cleared, now: nine + 60)
        #expect(file.load(now: nine + 2).entries.map(\.text) == ["Keep this"])
        #expect(try !String(contentsOf: file.url, encoding: .utf8).contains("private tail"))
        try file.save(recent, now: nine + 60)
        try file.clear()
        #expect(file.load(now: nine + 2).entries.isEmpty)
        for _ in 0..<RecentDictations.limit { recent.add("Hi", app: "", at: nine + 2, answer: "Hello") }
        #expect(recent.entries.allSatisfy { $0.fullTyping == nil })
        try file.save(recent, now: nine + 60)
        #expect(try !String(contentsOf: file.url, encoding: .utf8).contains("private tail"))
        recent.removeAll()
        #expect(recent.entries.isEmpty)
    }

    @Test("Re-enabling saving after a week drops typed text even before opening the chat")
    func resumeSaving() throws {
        var memory = RecentDictations()
        memory.add("Reply", app: "Mail", at: nine, steps: ["Typing “A…”"], fullTyping: [0: "Typing “A private tail”"])
        memory.add("Keep this", app: "Notes", at: nine + 60)
        #expect(!FileManager.default.fileExists(atPath: file.url.path))
        let wake = try #require(memory.nextExpiry)
        #expect(wake == nine + RecentDictations.maxAge + 1)
        try file.save(memory, now: wake)
        memory.prune(now: wake)
        #expect(memory.entries.map(\.text) == ["Keep this", "Reply"])
        #expect(memory.entries.last?.fullTyping == nil)
        #expect(memory.nextExpiry == wake + 60)
        let onDisk = try JSONDecoder().decode([RecentDictations.Entry].self, from: Data(contentsOf: file.url))
        #expect(onDisk.map(\.text) == ["Keep this", "Reply"])
        #expect(try !String(contentsOf: file.url, encoding: .utf8).contains("private tail"))
    }

    @Test("A failed expiry rewrite is reported and retry removes the typed text")
    func retryExpiry() throws {
        var recent = RecentDictations()
        recent.add("Reply", app: "Mail", at: nine, steps: ["Typing “A…”"], fullTyping: [0: "Typing “A private tail”"])
        recent.add("Keep this", app: "Notes", at: nine + 60)
        try file.save(recent, now: nine + 60)
        let folder = file.url.deletingLastPathComponent().path
        let manager = FileManager.default
        try manager.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder)
        defer { try? manager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder) }
        var failed = false
        let pruned = file.load(now: nine + RecentDictations.maxAge + 1) { failed = true }
        #expect(failed)
        #expect(pruned.entries.allSatisfy { $0.fullTyping == nil })
        #expect(try String(contentsOf: file.url, encoding: .utf8).contains("private tail"))
        try manager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder)
        try file.save(pruned, now: nine + RecentDictations.maxAge + 1)
        #expect(try !String(contentsOf: file.url, encoding: .utf8).contains("private tail"))
        #expect(file.load(now: nine + RecentDictations.maxAge + 1).entries == pruned.entries)
    }

    @Test("Retrying a failed 501st write removes the evicted draft and preserves all newer entries")
    func retryEviction() throws {
        var recent = RecentDictations()
        recent.add("Reply", app: "Mail", at: nine, steps: ["Typing “A…”"], fullTyping: [0: "Typing “A private tail”"])
        for i in 1..<RecentDictations.limit { recent.add("Note", app: "", at: nine + Double(i), answer: "Noted") }
        let now = nine + Double(RecentDictations.limit)
        try file.save(recent, now: now)
        recent.add("Newest", app: "", at: now, answer: "New")
        try expectWriteFailure {
            try file.save(recent, now: now)
        }
        #expect(try String(contentsOf: file.url, encoding: .utf8).contains("private tail"))
        try file.save(recent, now: now)
        #expect(try !String(contentsOf: file.url, encoding: .utf8).contains("private tail"))
        #expect(file.load(now: now).entries == recent.entries)
    }

    @Test("After a failed deletion a fresh history file can clear the draft without loading it")
    func retryDisabled() throws {
        var recent = RecentDictations()
        recent.add("Reply", app: "Mail", at: nine, steps: ["Typing “A…”"], fullTyping: [0: "Typing “A private tail”"])
        try file.save(recent, now: nine)
        try expectWriteFailure { try file.clear() }
        #expect(try String(contentsOf: file.url, encoding: .utf8).contains("private tail"))
        try HistoryFile(url: file.url).clear()
        #expect(!FileManager.default.fileExists(atPath: file.url.path))
    }

    private func expectWriteFailure(_ write: () throws -> Void) throws {
        let path = file.url.deletingLastPathComponent().path
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: path) }
        #expect(throws: (any Error).self) { try write() }
    }

    @Test("Clearing takes the old turn timings beside history; none there is fine, a failure says so")
    func oldTimings() throws {
        try file.clearOldTimings()
        let morse = file.url.deletingLastPathComponent()
        let timings = morse.appendingPathComponent("turns.jsonl")
        try FileManager.default.createDirectory(at: morse, withIntermediateDirectories: true)
        try Data("{}".utf8).write(to: timings)
        try expectWriteFailure { try file.clearOldTimings() }
        try file.clearOldTimings()
        #expect(!FileManager.default.fileExists(atPath: timings.path))
    }

    @Test("No file, or a broken one, is an empty history")
    func missingOrBroken() throws {
        #expect(file.load().entries.isEmpty)
        try FileManager.default.createDirectory(
            at: file.url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: file.url)
        #expect(file.load().entries.isEmpty)
    }

    @Test("Morse creates a private folder and saves owner-only history even over a readable file")
    func ownerOnly() throws {
        var recent = RecentDictations()
        recent.add("hello", app: "Notes", at: nine)
        try file.save(recent, now: nine + 60)
        #expect(try FileManager.default.attributesOfItem(atPath: file.url.path)[.posixPermissions] as? Int == 0o600)
        let folder = file.url.deletingLastPathComponent().path
        #expect(try FileManager.default.attributesOfItem(atPath: folder)[.posixPermissions] as? Int == 0o700)

        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: file.url.path)
        recent.add("again", app: "Notes", at: nine + 1)
        try file.save(recent, now: nine + 60)
        #expect(try FileManager.default.attributesOfItem(atPath: file.url.path)[.posixPermissions] as? Int == 0o600)
        // Nothing left behind from the write.
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder) == ["history.json"])
    }

    @Test("Loading drops what's gone past a week")
    func prunedOnLoad() throws {
        var recent = RecentDictations()
        recent.add("hello", app: "Notes", at: nine)
        try file.save(recent, now: nine + 60)
        #expect(file.load(now: nine + 8 * 86400).entries.isEmpty)
    }

    @Test("Clear deletes the file, and clearing twice is fine")
    func clear() throws {
        var recent = RecentDictations()
        recent.add("hello", app: "Notes", at: nine)
        try file.save(recent, now: nine + 60)
        try file.clear()
        #expect(!FileManager.default.fileExists(atPath: file.url.path))
        try file.clear()
    }

    @Test("A write still waiting when all history is cleared leaves no file behind")
    @MainActor func clearBeforeALateWrite() throws {
        var recent = RecentDictations()
        recent.add("Reply to Ana", app: "Mail", at: nine, answer: "Stopped", steps: [])
        try file.save(recent, now: nine)
        let late = LateWrite()
        var failed = false
        let desk = RequestDesk()
        desk.history = recent
        late.schedule { [file, nine] in
            do { try file.save(desk.history, now: nine) } catch { failed = true }
        }
        desk.history.removeAll()
        try file.clear()
        late.flush()
        #expect(!failed)
        #expect(!FileManager.default.fileExists(atPath: file.url.path))
    }

    @Test("Lives in Application Support, which iCloud doesn't sync")
    func place() {
        // Morse's folder, or Morse Dev's once it has run on this Mac (`AppIdentity`).
        let path = HistoryFile.standard.url.path
        #expect(path.hasSuffix("/Library/Application Support/\(AppIdentity.current.name)/history.json"))
        #expect(!path.contains("Mobile Documents"))
    }

    @Test("Kept only with history on, outside password fields and secure input")
    func rule() {
        #expect(HistoryRule.mayKeep(historyOn: true, secureInput: false, passwordField: false))
        #expect(!HistoryRule.mayKeep(historyOn: false, secureInput: false, passwordField: false))
        #expect(!HistoryRule.mayKeep(historyOn: true, secureInput: true, passwordField: false))
        #expect(!HistoryRule.mayKeep(historyOn: true, secureInput: false, passwordField: true))
    }
}

@Suite struct HistoryListRuleTests {
    @Test("Listed for this run unless it went to a password field or secure input was on")
    func listed() {
        #expect(HistoryRule.mayList(secureInput: false, passwordField: false))
        #expect(!HistoryRule.mayList(secureInput: true, passwordField: false))
        #expect(!HistoryRule.mayList(secureInput: false, passwordField: true))
    }
}
