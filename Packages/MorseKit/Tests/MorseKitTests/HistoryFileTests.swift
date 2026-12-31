import Foundation
import MorseCore
import Testing

@testable import MorseShell

@Suite("History on disk")
struct HistoryFileTests {
    let nine = Date(timeIntervalSince1970: 1_800_000_000)

    private let folder = TestFolder()
    private var file: HistoryFile { HistoryFile(url: folder.url.appendingPathComponent("Morse/history.json")) }

    @Test("What's saved comes back after a relaunch")
    func roundTrip() throws {
        var recent = RecentDictations()
        recent.add("Thanks Sam, that works for me.", app: "Mail", bundleID: "com.apple.mail", at: nine)
        recent.add("Ship it.", app: "Slack", at: nine + 60)
        try file.save(recent, now: nine + 60)
        #expect(file.load(now: nine + 120) == recent)
    }

    @Test("A failed deletion is reported, and a fresh history file can still clear without loading it")
    func retryDisabled() throws {
        var recent = RecentDictations()
        recent.add("Draft", app: "Notes", at: nine)
        try file.save(recent, now: nine)
        try expectWriteFailure { try file.clear() }
        #expect(try String(contentsOf: file.url, encoding: .utf8).contains("Draft"))
        try HistoryFile(url: file.url).clear()
        #expect(!FileManager.default.fileExists(atPath: file.url.path))
    }

    @Test("Retrying a failed 501st write removes the evicted dictation and preserves all newer entries")
    func retryEviction() throws {
        var recent = RecentDictations()
        recent.add("Evicted", app: "Mail", at: nine)
        for i in 1..<RecentDictations.limit { recent.add("Note", app: "", at: nine + Double(i)) }
        let now = nine + Double(RecentDictations.limit)
        try file.save(recent, now: now)
        recent.add("Newest", app: "", at: now)
        try expectWriteFailure { try file.save(recent, now: now) }
        #expect(try String(contentsOf: file.url, encoding: .utf8).contains("Evicted"))
        try file.save(recent, now: now)
        #expect(try !String(contentsOf: file.url, encoding: .utf8).contains("Evicted"))
        #expect(file.load(now: now).entries == recent.entries)
    }

    private func expectWriteFailure(_ write: () throws -> Void) throws {
        let path = file.url.deletingLastPathComponent().path
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: path) }
        #expect(throws: (any Error).self) { try write() }
    }

    @Test("Clearing takes the Assistant's old files beside history; none there is fine, a failure says so")
    func oldTimings() throws {
        try file.clearOldAssistantFiles()
        let morse = file.url.deletingLastPathComponent()
        let timings = morse.appendingPathComponent("turns.jsonl")
        try FileManager.default.createDirectory(at: morse, withIntermediateDirectories: true)
        try Data("{}".utf8).write(to: timings)
        try expectWriteFailure { try file.clearOldAssistantFiles() }
        try file.clearOldAssistantFiles()
        #expect(!FileManager.default.fileExists(atPath: timings.path))
    }

    @Test("An unreadable archive survives ordinary saves until the user clears it", arguments: ["not json", "[{}]"])
    func missingOrBroken(_ broken: String) throws {
        #expect(file.load().recovery == nil)
        try FileManager.default.createDirectory(
            at: file.url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(broken.utf8).write(to: file.url)
        var recent = file.load()
        #expect(recent.entries.isEmpty)
        #expect(recent.recovery == .unreadable)
        recent.add("New", app: "Notes")
        #expect(throws: CocoaError.self) { try file.save(recent) }
        #expect(try String(contentsOf: file.url, encoding: .utf8) == broken)
        recent.removeAll()
        try file.save(recent)
        #expect(!FileManager.default.fileExists(atPath: file.url.path))
    }

    @Test("One corrupt row doesn't hide good rows or prevent normal expiry")
    func partialRecovery() throws {
        var recent = RecentDictations()
        recent.add("Expired", app: "Notes", at: nine)
        recent.add("Good", app: "Notes", at: nine + 60)
        try file.save(recent, now: nine + 60)
        let json = try String(contentsOf: file.url, encoding: .utf8)
        try ("[null," + String(json.dropFirst())).write(to: file.url, atomically: true, encoding: .utf8)
        let now = nine + RecentDictations.maxAge + 1
        let loaded = file.load(now: now)
        #expect(loaded.recovery == .partial)
        #expect(loaded.entries.map(\.text) == ["Good"])
        #expect(file.load(now: now).recovery == nil)
        #expect(try !String(contentsOf: file.url, encoding: .utf8).contains("Expired"))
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

    @Test("Lives in Application Support, which iCloud doesn't sync")
    func place() {
        // Morse's folder, or Morse Dev's once it has run on this Mac (`AppIdentity`).
        let path = AppIdentity.current.folder.path
        #expect(path.hasSuffix("/Library/Application Support/\(AppIdentity.current.name)"))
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
