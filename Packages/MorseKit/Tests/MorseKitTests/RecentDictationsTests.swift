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
}
