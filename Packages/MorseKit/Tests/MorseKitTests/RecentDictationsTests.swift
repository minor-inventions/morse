import Foundation
import MorseCore
import Testing

@Suite("What you said: the dictations since Morse started")
struct RecentDictationsTests {
    let nine = Date(timeIntervalSince1970: 1_800_000_000)

    @Test("Starts empty")
    func startsEmpty() {
        #expect(RecentDictations().entries.isEmpty)
    }

    @Test("Newest first, each with its app and time")
    func newestFirst() {
        var recent = RecentDictations()
        recent.add("Thanks Sam, that works for me.", app: "Mail", at: nine)
        recent.add("Make the effect depend on lastText", app: "Ghostty", at: nine + 60)
        recent.add("Can we move Thursday's call?", app: "Slack", at: nine + 120)
        #expect(recent.entries.map(\.app) == ["Slack", "Ghostty", "Mail"])
        #expect(recent.entries.map(\.date) == [nine + 120, nine + 60, nine])
        #expect(recent.entries.last?.text == "Thanks Sam, that works for me.")
    }

    @Test("Keeps only the last 50")
    func capped() {
        var recent = RecentDictations()
        for index in 1...60 { recent.add("dictation \(index)", app: "Notes", at: nine + Double(index)) }
        #expect(recent.entries.count == RecentDictations.limit)
        #expect(recent.entries.first?.text == "dictation 60")
        #expect(recent.entries.last?.text == "dictation 11")
    }

    @Test("Two identical dictations are still two rows")
    func distinctIDs() {
        var recent = RecentDictations()
        recent.add("Yes.", app: "Slack", at: nine)
        recent.add("Yes.", app: "Slack", at: nine)
        #expect(Set(recent.entries.map(\.id)).count == 2)
    }

    @Test("A preview is one paragraph: line breaks and runs of spaces become one space")
    func preview() {
        var recent = RecentDictations()
        recent.add("  First line.\n\nSecond   line,\tand a tab. ", app: "Notes", at: nine)
        #expect(recent.entries[0].preview == "First line. Second line, and a tab.")
    }

    @Test("How long ago: now, then minutes, then the time today, then the day")
    func age() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let now = Date(timeIntervalSince1970: 1_800_000_000)  // 08:00 UTC
        let age = { (seconds: Double) in RecentDictations.Age(of: now - seconds, now: now, calendar: calendar) }
        #expect(age(0) == .now)
        #expect(age(59) == .now)
        #expect(age(60) == .minutes(1))
        #expect(age(59 * 60 + 59) == .minutes(59))
        #expect(age(60 * 60) == .today(now - 3600))
        #expect(age(8 * 3600 - 1) == .today(now - 8 * 3600 + 1))
        #expect(age(8 * 3600 + 1) == .earlier(now - 8 * 3600 - 1))
        // A clock moved back: not "in the future", just now.
        #expect(age(-30) == .now)
    }

    @Test("Keeps the app's bundle ID, when there is one, to show its icon")
    func bundleID() {
        var recent = RecentDictations()
        recent.add("Hi.", app: "Slack", bundleID: "com.tinyspeck.slackmacgap", at: nine)
        recent.add("Hi.", app: "", at: nine)
        #expect(recent.entries.map(\.bundleID) == [nil, "com.tinyspeck.slackmacgap"])
    }
}
