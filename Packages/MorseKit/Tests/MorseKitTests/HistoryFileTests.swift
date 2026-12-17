import Foundation
import MorseCore
import Testing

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
        try file.save(recent)
        #expect(file.load(now: nine + 120) == recent)
    }

    @Test("Clearing takes the old turn timings beside history; none there is fine, a failure says so")
    func oldTimings() throws {
        try file.clearOldTimings()
        let morse = file.url.deletingLastPathComponent()
        let timings = morse.appendingPathComponent("turns.jsonl")
        try FileManager.default.createDirectory(at: morse, withIntermediateDirectories: true)
        try Data("{}".utf8).write(to: timings)
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: morse.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: morse.path) }
        #expect(throws: (any Error).self) { try file.clearOldTimings() }
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: morse.path)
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
        try file.save(recent)
        #expect(try FileManager.default.attributesOfItem(atPath: file.url.path)[.posixPermissions] as? Int == 0o600)
        let folder = file.url.deletingLastPathComponent().path
        #expect(try FileManager.default.attributesOfItem(atPath: folder)[.posixPermissions] as? Int == 0o700)

        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: file.url.path)
        recent.add("again", app: "Notes", at: nine + 1)
        try file.save(recent)
        #expect(try FileManager.default.attributesOfItem(atPath: file.url.path)[.posixPermissions] as? Int == 0o600)
        // Nothing left behind from the write.
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder) == ["history.json"])
    }

    @Test("Loading drops what's gone past a week")
    func prunedOnLoad() throws {
        var recent = RecentDictations()
        recent.add("hello", app: "Notes", at: nine)
        try file.save(recent)
        #expect(file.load(now: nine + 8 * 86400).entries.isEmpty)
    }

    @Test("Clear deletes the file, and clearing twice is fine")
    func clear() throws {
        var recent = RecentDictations()
        recent.add("hello", app: "Notes", at: nine)
        try file.save(recent)
        try file.clear()
        #expect(!FileManager.default.fileExists(atPath: file.url.path))
        try file.clear()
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
