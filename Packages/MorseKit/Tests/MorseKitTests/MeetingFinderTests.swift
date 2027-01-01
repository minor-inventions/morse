import Foundation
import MorseText
import Testing

@testable import MorseMeetings

/// Meetings in the search window. What answers a question, and what a key does, is tested in Core.
@MainActor
struct MeetingFinderTests {
    let clock = ManualClock()

    func meeting(_ title: String, _ said: [String], notes: String? = nil, aside: String? = nil) -> Meeting {
        var meeting = Meeting(platform: nil, started: Date(timeIntervalSince1970: 0))
        meeting.title = title
        meeting.transcript = said.enumerated().map {
            Said(start: Double($0) * 60, end: Double($0) * 60 + 5, speaker: "Priya", text: $1)
        }
        meeting.notes = notes
        meeting.asides = aside.map { [Said(start: 1, end: 2, speaker: "You", text: $0)] }
        return meeting
    }

    func finder(_ meetings: [Meeting]) -> MeetingFinder {
        let finder = MeetingFinder(sleeper: clock)
        finder.use(meetings)
        return finder
    }

    /// Types, lets it settle and waits for what it finds.
    func search(_ finder: MeetingFinder, _ text: String) async throws {
        finder.handle(.typed(text))
        try await clock.waitForTimers(1)
        clock.advance(by: .milliseconds(120))
        try await settled(finder)
    }

    func settled(_ finder: MeetingFinder) async throws {
        // timing-ok: a capped poll for a search on another thread.
        for _ in 0..<1000 where finder.searching { try await Task.sleep(for: .milliseconds(5)) }
        #expect(!finder.searching)
    }

    @Test func aLineOpensItsMeetingThere() async throws {
        let pricing = meeting("Stripe", ["Hello.", "Ok.", "Let’s go with flat pricing."], notes: "- Flat pricing")
        let finder = finder([meeting("Lunch", ["Soup?"]), pricing])
        try await search(finder, "pricing")
        #expect(finder.lines.map(\.line) == [2, nil])
        #expect(finder.lines.map(\.at) == [120, nil])
        #expect(finder.lines.map(\.leads) == [true, false])
        #expect(finder.lines.map(\.speaker) == ["Priya", "Notes"])
        #expect(finder.lines.first?.text == "Let’s go with flat pricing.")
        #expect(finder.lines.allSatisfy { $0.meeting == pricing.id && $0.title == "Stripe" })
        #expect(finder.chosenLine == finder.lines[0])
        finder.handle(.down)
        #expect(finder.chosenLine == finder.lines[1] && finder.picked)
        finder.handle(.up)
        finder.handle(.submit)
        #expect(finder.outcome == .line(finder.lines[0]))
    }

    @Test func aPickDoesntOutliveWhatWasTyped() async throws {
        let finder = finder([meeting("One", ["Pricing.", "Flat pricing."])])
        try await search(finder, "pricin")
        finder.handle(.down)
        #expect(finder.picked)
        // Return now waits for the apps again.
        finder.handle(.typed("pricing"))
        #expect(!finder.picked)
    }

    @Test func appsComeFirst() async throws {
        let finder = finder([meeting("Calendar", ["The calendar is full."])])
        finder.handle(.typed("calendar"))
        finder.handle(.ready(1))
        try await search(finder, "calendar")
        #expect(finder.chosen == 0 && finder.chosenLine == nil)
        finder.handle(.submit)
        #expect(finder.outcome == .ready(0))
        // It didn't open: the window goes on, with what's typed by now.
        finder.handle(.typed("full"))
        finder.again()
        finder.handle(.ready(0))
        #expect(finder.outcome == nil)
        try await clock.waitForTimers(1)
        try await search(finder, "full ")
        #expect(finder.chosenLine == finder.lines.first)
        finder.open(try #require(finder.lines.first))
        #expect(finder.outcome == .line(finder.lines[0]))
    }

    @Test func whatTheySaidToThemselvesStaysOut() async throws {
        let finder = finder([meeting("Call", ["Hi."], aside: "Ask about pricing")])
        try await search(finder, "pricing")
        #expect(finder.lines.isEmpty && !finder.failed)
    }

    @Test func anOldClickOpensNothing() async throws {
        let finder = finder([meeting("One", ["A banana."]), meeting("Two", ["An orange."])])
        try await search(finder, "banana")
        let old = try #require(finder.lines.first)
        try await search(finder, "orange")
        finder.open(old)
        #expect(finder.outcome == nil)
        // A space Core doesn't count as one.
        try await search(finder, " \u{FE0F}")
        finder.handle(.submit)
        #expect(finder.outcome != .ready(0))
    }

    @Test func aTranscriptThatArrivesIsSearched() async throws {
        var call = meeting("Call", [])
        let finder = finder([call])
        try await search(finder, "pricing")
        #expect(finder.lines.isEmpty)
        call.transcript = [Said(start: 0, end: 1, speaker: "Priya", text: "Flat pricing.")]
        finder.use([call])
        finder.handle(.submit)
        try await settled(finder)
        #expect(finder.outcome == .line(try #require(finder.lines.first)))
    }

    @Test func aDeletedMeetingGoesAtOnce() async throws {
        let one = meeting("One", ["Flat pricing."])
        let two = meeting("Two", ["Tiered pricing."])
        let finder = finder([one, two])
        try await search(finder, "pricing")
        #expect(Set(finder.lines.map(\.meeting)) == [one.id, two.id])
        finder.use([two])
        #expect(finder.lines.isEmpty)
        try await settled(finder)
        #expect(finder.lines.map(\.meeting) == [two.id])
        // Nothing typed, nothing shown.
        finder.handle(.typed(" "))
        #expect(finder.lines.isEmpty)
        finder.handle(.escape)
        #expect(finder.outcome == .closed)
    }
}
