import Foundation
import Testing

@testable import MorseShell
@testable import MorseSpeech

@Suite("Insights from the daily counts")
struct InsightsSummaryTests {
    // 2027-01-15 20:00 UTC, a Friday: noon in Los Angeles.
    let now = Date(timeIntervalSince1970: 1_800_043_200)
    let day: TimeInterval = 86400

    var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        return calendar
    }

    private func words(_ count: Int) -> String {
        Array(repeating: "word", count: count).joined(separator: " ")
    }

    private func said(
        _ count: Int, seconds: Double = 0, codeNames: Int = 0, app: String? = "com.mitchellh.ghostty",
        secureInput: Bool = false, passwordField: Bool = false
    ) -> DailyTotals.Dictation {
        let changes =
            (0..<codeNames).map { Change(source: "code-files", range: $0..<($0 + 1)) }
            + [Change(source: TextRules.spelling, range: 0..<1)]
        return DailyTotals.Dictation(
            text: words(count), seconds: seconds, changes: changes, bundleID: app,
            secureInput: secureInput, passwordField: passwordField)
    }

    @Test("This week's words against the 7 days before, across the boundary between them")
    func weeks() throws {
        var totals = DailyTotals()
        // This week: today and the 6 days before it. 1,180 words.
        totals.add(said(500), at: now - 60, calendar: calendar)
        totals.add(said(80), at: now - 3 * day, calendar: calendar)
        totals.add(said(600), at: now - 6 * day, calendar: calendar)
        // The week before: days 7 to 13 back. 1,000 words.
        totals.add(said(700), at: now - 7 * day, calendar: calendar)
        totals.add(said(300), at: now - 13 * day, calendar: calendar)
        // Older than both: not counted.
        totals.add(said(9000), at: now - 14 * day, calendar: calendar)

        let summary = try #require(InsightsSummary(totals, now: now, calendar: calendar))
        #expect(summary.thisWeek == 1180)
        #expect(summary.lastWeek == 1000)
        #expect(summary.weekLabel == "words this week, up 18%")
    }

    @Test("Words a minute come from the last 7 days' recordings, and only after 2 minutes of them")
    func speed() throws {
        var totals = DailyTotals()
        // 90 s and 300 words: too little to say.
        totals.add(said(150, seconds: 60), at: now - 60, calendar: calendar)
        totals.add(said(150, seconds: 30), at: now - 2 * day, calendar: calendar)
        // Before this week: not part of the speed.
        totals.add(said(1000, seconds: 60), at: now - 8 * day, calendar: calendar)
        #expect(try #require(InsightsSummary(totals, now: now, calendar: calendar)).wordsPerMinute == nil)

        // 30 s more makes 2 minutes and 380 words: 190 a minute.
        totals.add(said(80, seconds: 30), at: now - 5 * day, calendar: calendar)
        // Words without a recording time (filled from history) don't count toward it.
        totals.add(said(500, seconds: 0), at: now - 60, calendar: calendar)
        #expect(try #require(InsightsSummary(totals, now: now, calendar: calendar)).wordsPerMinute == 190)
    }

    @Test("Code names spelled right this week come from the code-words stage only")
    func codeNames() throws {
        var totals = DailyTotals()
        totals.add(said(10, codeNames: 3), at: now - 60, calendar: calendar)
        totals.add(said(10, codeNames: 2), at: now - 6 * day, calendar: calendar)
        totals.add(said(10, codeNames: 40), at: now - 7 * day, calendar: calendar)
        totals.add(said(10), at: now - 60, calendar: calendar)
        #expect(try #require(InsightsSummary(totals, now: now, calendar: calendar)).codeNames == 5)
    }

    @Test("What went to a password field or was said under secure input isn't counted")
    func secure() throws {
        var totals = DailyTotals()
        totals.add(said(10, seconds: 200, secureInput: true), at: now - 60, calendar: calendar)
        totals.add(said(10, seconds: 200, passwordField: true), at: now - 60, calendar: calendar)
        #expect(totals.days.isEmpty)
        #expect(InsightsSummary(totals, now: now, calendar: calendar) == nil)
    }

    @Test(
        "On the first day the words are today's; with no week before, there's no change",
        arguments: [
            (startedDaysAgo: 0, this: 212, last: 0, label: "words today"),
            (startedDaysAgo: 3, this: 212, last: 0, label: "words this week"),
            (startedDaysAgo: 9, this: 212, last: 241, label: "words this week, down 12%"),
            (startedDaysAgo: 9, this: 1, last: 1, label: "word this week, the same as the week before"),
        ])
    func labels(startedDaysAgo: Int, this: Int, last: Int, label: String) throws {
        var totals = DailyTotals()
        totals.add(said(this), at: now - Double(startedDaysAgo == 0 ? 0 : 1) * day, calendar: calendar)
        if startedDaysAgo > 0 { totals.add(said(0), at: now - Double(startedDaysAgo) * day, calendar: calendar) }
        if last > 0 { totals.add(said(last), at: now - 8 * day, calendar: calendar) }
        #expect(try #require(InsightsSummary(totals, now: now, calendar: calendar)).weekLabel == label)
    }

    @Test(
        "The menu bar's line: words a minute, or under 2 minutes of talking, today's words",
        arguments: [
            (today: 212, todaySeconds: 80.0, earlier: 0, label: "212 words today"),
            (today: 1, todaySeconds: 1.0, earlier: 0, label: "1 word today"),
            (today: 304, todaySeconds: 120.0, earlier: 0, label: "152 words a minute"),
            // Nothing yet today and too little to time: this week's words.
            (today: 0, todaySeconds: 0.0, earlier: 1_480, label: "1,480 words this week"),
        ])
    func glance(today: Int, todaySeconds: Double, earlier: Int, label: String) throws {
        var totals = DailyTotals()
        if today > 0 { totals.add(said(today, seconds: todaySeconds), at: now - 60, calendar: calendar) }
        if earlier > 0 { totals.add(said(earlier), at: now - 2 * day, calendar: calendar) }
        let summary = try #require(InsightsSummary(totals, now: now, calendar: calendar))
        #expect(summary.glance(locale: Locale(identifier: "en_US")) == label)
    }

    @Test("Without a speed, Home says when it shows and how much talking is timed so far, in two lines at most")
    func untilSpeed() throws {
        var totals = DailyTotals()
        totals.add(said(661), at: now - 2 * day, calendar: calendar)
        let none = try #require(InsightsSummary(totals, now: now, calendar: calendar))
        #expect(none.untilSpeed == "Speed shows after 2 min of talking")
        totals.add(said(107, seconds: 38.2), at: now - 60, calendar: calendar)
        let some = try #require(InsightsSummary(totals, now: now, calendar: calendar))
        #expect(some.untilSpeed == "Speed shows after 2 min of talking · 38 s so far")
        totals.add(said(300, seconds: 120), at: now - 60, calendar: calendar)
        #expect(try #require(InsightsSummary(totals, now: now, calendar: calendar)).untilSpeed == nil)
    }
}
