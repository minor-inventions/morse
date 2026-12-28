import Foundation
import Testing

@testable import MorseShell
@testable import MorseSpeech

@Suite("Daily counts on disk")
struct TotalsFileTests {
    // 2027-01-15 20:00 UTC, a Friday: noon in Los Angeles.
    let now = Date(timeIntervalSince1970: 1_800_043_200)
    let day: TimeInterval = 86400

    private let folder = TestFolder()
    private var file: TotalsFile { TotalsFile(url: folder.url.appendingPathComponent("Morse/totals.json")) }

    var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        return calendar
    }

    private func said(_ text: String, app: String?) -> DailyTotals.Dictation {
        DailyTotals.Dictation(
            text: text, seconds: 4.2, changes: [Change(source: "code-files", range: 0..<5)], bundleID: app,
            secureInput: false, passwordField: false)
    }

    @Test("Saved counts come back after a relaunch, owner-only, with nothing that was said in them")
    func roundTrip() throws {
        var totals = DailyTotals()
        totals.add(
            said("Rename fetchUser in AccountStore.swift", app: "com.todesktop.cursor"), at: now, calendar: calendar)
        totals.add(said("Thanks Sam, that works for me.", app: "com.apple.mail"), at: now - day, calendar: calendar)
        try file.save(totals)

        #expect(file.load() == totals)
        #expect(try FileManager.default.attributesOfItem(atPath: file.url.path)[.posixPermissions] as? Int == 0o600)
        let saved = try String(contentsOf: file.url, encoding: .utf8)
        for said in ["Rename", "fetchUser", "AccountStore", ".swift", "Thanks", "Sam"] {
            #expect(!saved.contains(said))
        }
        // Dates, numbers and app IDs only.
        let days = try #require(try JSONSerialization.jsonObject(with: Data(saved.utf8)) as? [[String: Any]])
        #expect(days.map { $0["date"] as? String } == ["2027-01-14", "2027-01-15"])
        #expect(
            Set(days.flatMap { $0.keys }) == [
                "date", "words", "dictations", "seconds", "timedWords", "codeNames", "apps",
            ])
    }

    @Test("A file from an older or newer build still loads, so months of counts aren't replaced by history's week")
    func otherBuilds() throws {
        let older = #"[{"date":"2027-01-14","words":12,"dictations":2,"seconds":5.5}]"#
        let newer =
            #"[{"date":"2027-01-15","words":3,"dictations":1,"seconds":1,"timedWords":3,"codeNames":0,"apps":{},"later":7}]"#
        for (json, date) in [(older, "2027-01-14"), (newer, "2027-01-15")] {
            try FileManager.default.createDirectory(
                at: file.url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(json.utf8).write(to: file.url)
            let loaded = try #require(file.load())
            #expect(loaded.days.map { $0.date } == [date])
        }
        let loaded = try #require(
            try? JSONDecoder().decode(DailyTotals.self, from: Data(older.utf8)))
        #expect(loaded.days[0].words == 12)
        #expect(loaded.days[0].timedWords == 0)
        #expect(loaded.days[0].codeNames == 0)
        #expect(loaded.days[0].apps.isEmpty)
    }

    @Test("A missing file permits backfill and a later session reads the saved counts")
    func missingCounts() throws {
        var session = TotalsFile.Session(file)
        let missing = try session.load()
        #expect(missing == nil)
        var totals = DailyTotals()
        totals.add(said("one two", app: nil), at: now, calendar: calendar)
        try session.save(totals)
        var reopened = TotalsFile.Session(file)
        let saved = try reopened.load()
        #expect(saved == totals)
    }

    @Test("An unreadable file survives both new counts and empty syncs until explicit erasure")
    func protectCounts() throws {
        try file.save(DailyTotals())
        let original = Data("invalid counts".utf8)
        try original.write(to: file.url)
        var session = TotalsFile.Session(file)
        #expect(throws: DecodingError.self) { try session.load() }
        var totals = DailyTotals()
        totals.add(said("one two", app: nil), at: now, calendar: calendar)
        try session.save(totals)
        try session.save(DailyTotals())
        #expect(try Data(contentsOf: file.url) == original)
        try session.clear()
        #expect(!FileManager.default.fileExists(atPath: file.url.path))
        try session.save(totals)
        #expect(file.load() == totals)
    }

    @Test("A read error still protects the file when access returns")
    func readFailure() throws {
        try FileManager.default.createDirectory(at: file.url, withIntermediateDirectories: true)
        var session = TotalsFile.Session(file)
        #expect(throws: (any Error).self) { try session.load() }
        try FileManager.default.removeItem(at: file.url)
        var original = DailyTotals()
        original.add(said("one two", app: nil), at: now, calendar: calendar)
        try file.save(original)
        try session.save(DailyTotals())
        #expect(file.load() == original)
    }

    @Test("Clearing deletes the file; already gone is fine")
    func clear() throws {
        var totals = DailyTotals()
        totals.add(said("hello", app: nil), at: now, calendar: calendar)
        try file.save(totals)
        try file.clear()
        #expect(!FileManager.default.fileExists(atPath: file.url.path))
        #expect(file.load() == nil)
        try file.clear()
    }

    @Test("Filled once from history's dictations, without their recording time; questions don't count")
    func backfill() throws {
        var recent = RecentDictations()
        recent.add("one two three", app: "Ghostty", bundleID: "com.mitchellh.ghostty", at: now - 2 * day)
        recent.add("four five", app: "Ghostty", bundleID: "com.mitchellh.ghostty", at: now - 2 * day + 60)
        recent.add("what changed", app: "Ghostty", at: now - 60, answer: "Nothing yet.")
        recent.add("six", app: "Mail", bundleID: "com.apple.mail", at: now - 30)
        let totals = DailyTotals(backfilling: recent.entries, calendar: calendar)
        #expect(totals.days.map { $0.date } == ["2027-01-13", "2027-01-15"])
        #expect(totals.days.map { $0.words } == [5, 1])
        #expect(totals.days.map { $0.dictations } == [2, 1])
        #expect(totals.days.map { $0.seconds } == [0, 0])
        #expect(totals.days[0].apps == ["com.mitchellh.ghostty": 2])
    }
}
