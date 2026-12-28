import Foundation
import Testing

@testable import MorseShell

@Suite("Find a prompt in History")
struct HistorySearchTests {
    @Test func copyChoice() {
        var recent = RecentDictations()
        recent.add("Dictation", app: "Notes", at: now - 2)
        recent.add("Question", app: "Notes", at: now - 1, answer: "Answer")
        recent.add("Interrupted", app: "Notes", at: now, answer: "  ")
        #expect(recent.entries.map(\.historyCopyText) == ["Interrupted", "Answer", "Dictation"])
    }

    // 08:07 UTC: seven minutes past a quarter hour, so no time zone has midnight between
    // `now` and the minute or two before it. At 08:00 UTC it is midnight in Pacific time.
    let now = Date(timeIntervalSince1970: 1_800_000_420)

    @Test("The filter lists each identified dictation app once, newest first, using its latest name")
    func apps() {
        var recent = RecentDictations()
        recent.add("First", app: "Old name", bundleID: "notes", at: now - 80)
        recent.add("Where?", app: "Mail", bundleID: "mail", at: now - 70, answer: "Here")
        recent.add("Last", app: "Notes", bundleID: "notes", at: now - 60)
        recent.add("Missing identifier", app: "Browser", at: now)
        recent.add("Empty identifier", app: "Chat", bundleID: "", at: now)
        recent.add("No name", app: "", bundleID: "editor", at: now)

        let apps = HistorySearch.apps(in: recent)
        #expect(apps.map(\.id) == ["notes"])
        #expect(apps.map(\.name) == ["Notes"])
        #expect(HistorySearch(recent, query: "").days.flatMap(\.entries).count == 6)
    }

    @Test("Blank app names and identifiers leave dictations searchable without adding filter choices")
    func blankAppMetadata() {
        var recent = RecentDictations()
        recent.add("Earlier", app: "Notes", bundleID: "notes", at: now - 2)
        recent.add("Draft one", app: " \t\n", bundleID: "notes", at: now - 1)
        recent.add("Draft two", app: "Mail", bundleID: "\u{00A0} ", at: now)

        let apps = HistorySearch.apps(in: recent)
        #expect(apps.map(\.id) == ["notes"])
        #expect(apps.map(\.name) == ["Notes"])
        let matches = HistorySearch(recent, query: "draft", scope: .dictations)
        #expect(matches.days.flatMap(\.entries).map(\.text) == ["Draft two", "Draft one"])
    }

    @Test("Assistant and History separate one local list before grouping, filtering and keyboard selection")
    func destinations() {
        var recent = RecentDictations()
        recent.add("Keep the route", app: "Notes", bundleID: "notes", at: now - 86400)
        recent.add("Which route?", app: "Maps", bundleID: "maps", at: now - 60, answer: "The coast")
        recent.add("A second route", app: "Notes", bundleID: "notes", at: now)
        recent.add("What next?", app: "Notes", bundleID: "notes", at: now, answer: "")
        let history = HistorySearch(recent, query: "route", scope: .dictations, bundleID: "notes")
        let questions = HistorySearch(recent, query: "", scope: .questions)
        #expect(history.days.count == 2)
        #expect(questions.days.count == 1)
        #expect(history.days.flatMap(\.entries).map(\.text) == ["A second route", "Keep the route"])
        #expect(questions.days.flatMap(\.entries).map(\.answer) == ["", "The coast"])
        let question = questions.move(.down, from: nil)
        #expect(question?.text == "What next?")
        #expect(history.entry(for: question?.id) == nil)
        #expect(questions.entry(for: history.move(.down, from: nil)?.id) == nil)
        #expect(HistorySearch(recent, query: "maps route", scope: .questions).days.first?.entries.count == 1)
        #expect(HistorySearch(recent, query: "coast", scope: .questions).days.isEmpty)
        #expect(HistorySearch(recent, query: "", scope: .dictations, bundleID: "maps").days.isEmpty)
        #expect(recent.entries.count == 4)
    }

    @Test("Question-only history has no app filter or selectable dictation")
    func noDictations() {
        var recent = RecentDictations()
        recent.add("Where?", app: "Notes", bundleID: "notes", at: now, answer: "Here")
        #expect(HistorySearch.apps(in: recent).isEmpty)
        #expect(HistorySearch(recent, query: "", scope: .dictations).move(.down, from: nil) == nil)
        #expect(HistorySearch(recent, query: "", scope: .questions).move(.down, from: nil)?.text == "Where?")
        #expect(HistorySearch(RecentDictations(), query: "", scope: .questions).days.isEmpty)
    }

    @Test("An app selection narrows results by identity before searching and moving between days")
    func selectedApp() {
        var recent = RecentDictations()
        recent.add("Old trail", app: "Post", bundleID: "mail", at: now - 86400)
        recent.add("Mail the trail map", app: "Notes", bundleID: "notes", at: now)
        recent.add("Same name, different app", app: "Mail", bundleID: "other", at: now)
        recent.add("Another trail", app: "Mail", at: now)
        recent.add("Where?", app: "Mail", bundleID: "mail", at: now, answer: "On the trail")
        recent.add("New trail", app: "Mail", bundleID: "mail", at: now)

        let matches = HistorySearch(recent, query: "TRAIL", bundleID: "mail")
        #expect(matches.days.flatMap(\.entries).map(\.text) == ["New trail", "Old trail"])
        #expect(matches.move(.down, from: recent.entries.first?.id)?.text == "Old trail")
        #expect(matches.entry(for: recent.entries[2].id) == nil)
        let all = HistorySearch(recent, query: "", bundleID: "mail")
        #expect(all.days.flatMap(\.entries).map(\.text) == ["New trail", "Where?", "Old trail"])
        #expect(HistorySearch(recent, query: "", bundleID: "removed").days.isEmpty)
    }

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
        let midnight = Date(timeIntervalSince1970: 1_800_000_000)  // 08:00 UTC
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
