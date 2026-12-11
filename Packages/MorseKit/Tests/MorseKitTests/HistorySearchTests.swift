import Foundation
import MorseCore
import Testing

@Suite("Find a prompt on Home")
struct HistorySearchTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test("Every fragment matches the app or what I said, never the answer or bundle ID")
    func fragments() {
        var recent = RecentDictations()
        recent.add("Test AppModel.swift\nwith --dry-run", app: "Ghostty", at: now)
        recent.add("Test AppModels.swift", app: "Ghostty", at: now)
        recent.add("Test AppModel.swift", app: "Mail", bundleID: "ghost", at: now)
        recent.add("Where?", app: "Ghostty", at: now, answer: "In AppModel.swift")

        let matches = HistorySearch(recent, query: "  GHost  model.sw\t")
        #expect(matches.days.flatMap(\.entries).map(\.text) == ["Test AppModel.swift\nwith --dry-run"])
        #expect(HistorySearch(recent, query: "ghostty").days.first?.entries.count == 3)
        #expect(HistorySearch(recent, query: "--dry").days.first?.entries.count == 1)
        #expect(HistorySearch(recent, query: " \n").days.first?.entries == recent.entries)
    }

    @Test("Day boundaries use local midnight and omit days without matches")
    func days() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: -8 * 3600)!
        let midnight = now  // 08:00 UTC
        var recent = RecentDictations()
        recent.add("Fix A", app: "Code", at: midnight - 86401)
        recent.add("Skip", app: "Mail", at: midnight - 1)
        recent.add("Fix B", app: "Code", at: midnight)
        recent.add("Fix C", app: "Code", at: midnight + 1)

        let matches = HistorySearch(recent, query: "fix", calendar: calendar)
        #expect(matches.days.map(\.id) == [midnight, midnight - 172800])
        #expect(matches.days.map { $0.entries.map(\.text) } == [["Fix C", "Fix B"], ["Fix A"]])
    }

    @Test("Arrows cross days, skip filtered rows, stop at edges and never copy a hidden match")
    func navigation() {
        var recent = RecentDictations()
        recent.add("Fix AppModel.swift\nwithout --force", app: "Terminal", at: now - 86400)
        recent.add("Other", app: "Mail", at: now - 60)
        recent.add("Fix tests", app: "Code", at: now)
        let matches = HistorySearch(recent, query: "fix")
        let first = matches.move(.down, from: nil)
        #expect(first?.text == "Fix tests")
        let second = matches.move(.down, from: first?.id)
        #expect(matches.entry(for: second?.id)?.text == "Fix AppModel.swift\nwithout --force")
        #expect(matches.entry(for: nil) == nil)
        #expect(matches.move(.down, from: second?.id) == second)
        #expect(matches.move(.up, from: second?.id) == first)
        #expect(matches.move(.up, from: first?.id) == first)

        let other = HistorySearch(recent, query: "mail")
        #expect(other.entry(for: second?.id) == nil)
        #expect(other.move(.down, from: second?.id)?.text == "Other")
        #expect(HistorySearch(recent, query: "absent").move(.up, from: second?.id) == nil)
        #expect(HistorySearch(RecentDictations(), query: "").move(.down, from: first?.id) == nil)
    }
}
