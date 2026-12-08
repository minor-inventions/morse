import Foundation
import MorseCore
import Testing

@Suite("History on disk")
struct HistoryFileTests {
    let nine = Date(timeIntervalSince1970: 1_800_000_000)

    func file() -> HistoryFile {
        HistoryFile(
            url: FileManager.default.temporaryDirectory
                .appendingPathComponent("morse-history-\(UUID().uuidString)/Morse/history.json"))
    }

    @Test("What's saved comes back after a relaunch")
    func roundTrip() throws {
        let file = file()
        var recent = RecentDictations()
        recent.add("Thanks Sam, that works for me.", app: "Mail", bundleID: "com.apple.mail", at: nine)
        recent.add("Ship it.", app: "Slack", at: nine + 60)
        try file.save(recent)
        #expect(file.load(now: nine + 120) == recent)
    }

    @Test("No file, or a broken one, is an empty history")
    func missingOrBroken() throws {
        let file = file()
        #expect(file.load().entries.isEmpty)
        try FileManager.default.createDirectory(
            at: file.url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: file.url)
        #expect(file.load().entries.isEmpty)
    }

    @Test("Only this user can read the file")
    func ownerOnly() throws {
        let file = file()
        var recent = RecentDictations()
        recent.add("hello", app: "Notes", at: nine)
        try file.save(recent)
        let mode = try FileManager.default.attributesOfItem(atPath: file.url.path)[.posixPermissions] as? Int
        #expect(mode == 0o600)
    }

    @Test("A new Morse folder is owner-only, and an old file made readable is fixed on the next save")
    func folderAndOldFile() throws {
        let file = file()
        var recent = RecentDictations()
        recent.add("hello", app: "Notes", at: nine)
        try file.save(recent)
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
        let file = file()
        var recent = RecentDictations()
        recent.add("hello", app: "Notes", at: nine)
        try file.save(recent)
        #expect(file.load(now: nine + 8 * 86400).entries.isEmpty)
    }

    @Test("Clear deletes the file, and clearing twice is fine")
    func clear() throws {
        let file = file()
        var recent = RecentDictations()
        recent.add("hello", app: "Notes", at: nine)
        try file.save(recent)
        try file.clear()
        #expect(!FileManager.default.fileExists(atPath: file.url.path))
        try file.clear()
    }

    @Test("Lives in Application Support, which iCloud doesn't sync")
    func place() {
        let path = HistoryFile.standard.url.path
        #expect(path.hasSuffix("/Library/Application Support/Morse/history.json"))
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
