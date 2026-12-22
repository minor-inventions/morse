import Foundation
import Testing

@testable import MorseShell
@testable import MorseSpeech

@Suite("The Insights page's readout")
struct InsightsPageTests {
    // 2027-01-15 20:00 UTC, a Friday: noon in Los Angeles.
    let now = Date(timeIntervalSince1970: 1_800_043_200)
    let day: TimeInterval = 86400
    let locale = Locale(identifier: "en_US")

    var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        return calendar
    }

    private func said(_ words: Int, seconds: Double = 0, codeNames: Int = 0, app: String? = "com.mitchellh.ghostty")
        -> DailyTotals.Dictation
    {
        DailyTotals.Dictation(
            text: Array(repeating: "word", count: words).joined(separator: " "), seconds: seconds,
            changes: (0..<codeNames).map { Change(source: "code-files", range: $0..<($0 + 1)) }, bundleID: app,
            secureInput: false, passwordField: false)
    }

    private func page(_ totals: DailyTotals, taught: Int = 0) -> InsightsPage {
        InsightsPage(totals, taught: taught, now: now, calendar: calendar, locale: locale)
    }

    @Test("Progress never reaches two minutes before speed appears", arguments: [119.5, 119.99])
    func almostTimed(seconds: Double) throws {
        var totals = DailyTotals()
        totals.add(said(300, seconds: seconds), at: now, calendar: calendar)
        let summary = try #require(InsightsSummary(totals, now: now, calendar: calendar))
        #expect(summary.untilSpeed?.hasSuffix("1 min 59 s so far") == true)
        #expect(page(totals).measured.hasSuffix("1 min 59 s so far"))
    }

    @Test("Small changes keep their direction on every surface", arguments: [999, 1001])
    func smallChange(words: Int) throws {
        var totals = DailyTotals()
        totals.add(said(1000), at: now - 7 * day, calendar: calendar)
        totals.add(said(words, seconds: 300), at: now, calendar: calendar)
        let direction = words < 1000 ? "down" : "up"
        let summary = try #require(InsightsSummary(totals, now: now, calendar: calendar))
        let card = try #require(ShareCard(totals, now: now, calendar: calendar))
        #expect(summary.weekLabel == "words this week, \(direction) less than 1%")
        #expect(page(totals).comparison == "\(direction) less than 1% from 1,000")
        #expect(card.printout(calendar: calendar, locale: locale).facts.first?.text == summary.weekLabel)
    }

    @Test("This week's key lines: words against the week before, dictations, code names, taught, today")
    func week() {
        var totals = DailyTotals()
        // This week, Sat 9 – Fri 15 Jan: 1,180 words in 4 dictations, 2 of them today.
        totals.add(said(500, codeNames: 3), at: now - 60, calendar: calendar)
        totals.add(said(80), at: now - 120, calendar: calendar)
        totals.add(said(600, codeNames: 2), at: now - 6 * day, calendar: calendar)
        totals.add(said(0), at: now - 3 * day, calendar: calendar)
        // The week before: 1,000 words.
        totals.add(said(1000), at: now - 7 * day, calendar: calendar)

        let readout = page(totals, taught: 14)
        #expect(readout.range == "Sat 9 – Fri 15 Jan")
        #expect(readout.words == "1,180")
        #expect(readout.comparison == "up 18% from 1,000")
        #expect(readout.dictations == "4")
        #expect(readout.dictationsToday == "2 of them today")
        #expect(readout.codeNames == "5")
        #expect(readout.taught == "14")
        #expect(readout.taughtNoun == "words")
        #expect(readout.todayWords == "580 words")
        #expect(readout.today?.cells == 1)
    }

    @Test("Words a minute say what they were measured from; under 2 minutes of talking there's no number")
    func speed() {
        var totals = DailyTotals()
        // 62 min 22 s and 9,480 words: 152 a minute.
        totals.add(said(9480, seconds: 3742), at: now - 2 * day, calendar: calendar)
        totals.add(said(10), at: now - 20 * day, calendar: calendar)
        let readout = page(totals)
        #expect(readout.wordsPerMinute == 152)
        #expect(readout.measured == "Measured from 62 min 22 s\nof your speech this week.")

        var short = DailyTotals()
        short.add(said(212, seconds: 80), at: now, calendar: calendar)
        #expect(page(short).wordsPerMinute == nil)
    }

    @Test("The first week counts from the first day and has nothing to compare against")
    func firstWeek() {
        var totals = DailyTotals()
        totals.add(said(1240), at: now - 2 * day, calendar: calendar)
        totals.add(said(410), at: now, calendar: calendar)
        let readout = page(totals)
        #expect(readout.range == "Wed 13 – Fri 15 Jan")
        #expect(readout.comparison == "first week")
        #expect(readout.since == "Since 13 Jan")
        #expect(readout.totalWords == nil)
        #expect(readout.talked == "talked on 2 of 3 days")
    }

    @Test("Counting that began exactly 6 days ago is still the first week, not \"none the week before\"")
    func firstWeekSixDaysIn() {
        var totals = DailyTotals()
        totals.add(said(661), at: now - 6 * day, calendar: calendar)
        totals.add(said(713), at: now, calendar: calendar)
        let readout = page(totals)
        #expect(readout.range == "Sat 9 – Fri 15 Jan")
        #expect(readout.comparison == "first week")
        // A day earlier, and there's a week before this one to compare against.
        var older = totals
        older.add(said(1374), at: now - 7 * day, calendar: calendar)
        #expect(page(older).comparison == "the same as the week before")
    }

    @Test("Without a speed the hero is this week's words, with when the speed shows and how far along it is")
    func heroWithoutSpeed() {
        // Savi's first week: 3,746 words, only 38.2 s of it timed.
        var totals = DailyTotals()
        totals.add(said(661), at: now - 6 * day, calendar: calendar)
        totals.add(said(1981), at: now - 2 * day, calendar: calendar)
        totals.add(said(498), at: now - day, calendar: calendar)
        totals.add(said(606), at: now - 60, calendar: calendar)
        totals.add(said(107, seconds: 38.2), at: now - 120, calendar: calendar)
        let readout = page(totals)
        #expect(readout.wordsPerMinute == nil)
        #expect(readout.hero == "3,853")
        #expect(readout.heroLabel == "words this week")
        #expect(readout.measured == "Speed shows after 2 min of talking\n38 s so far")

        // Nothing timed yet: no "0 s so far".
        var untimed = DailyTotals()
        untimed.add(said(212), at: now, calendar: calendar)
        #expect(page(untimed).heroLabel == "words this week")
        #expect(page(untimed).measured == "Speed shows after 2 min of talking")

        // Past a minute, the progress counts minutes too.
        var more = DailyTotals()
        more.add(said(212, seconds: 95), at: now, calendar: calendar)
        #expect(page(more).measured.hasSuffix("\n1 min 35 s so far"))

        var timed = DailyTotals()
        timed.add(said(9480, seconds: 3742), at: now, calendar: calendar)
        #expect(page(timed).hero == "152")
        #expect(page(timed).heroLabel == "words a minute")
    }

    @Test("Rows with nothing in them are left out; words and dictations always show")
    func zeroRows() {
        var totals = DailyTotals()
        totals.add(said(400), at: now - day, calendar: calendar)
        let bare = page(totals)
        // The hero is this week's words, so no Words row: its comparison goes beside the range.
        #expect(bare.rows.map(\.key) == ["Dictations"])
        #expect(bare.rows.map(\.value) == ["1"])
        #expect(bare.rows.map(\.note) == ["none today"])
        #expect(bare.weekNote == "first week")
        // Nothing said today: no "0 words so far".
        #expect(bare.todayWords == nil)

        totals.add(said(300, codeNames: 2), at: now, calendar: calendar)
        let full = page(totals, taught: 1)
        #expect(full.rows.map(\.key) == ["Dictations", "Code names", "Taught"])
        #expect(full.rows.map(\.note) == ["1 of them today", "spelled right", "word"])

        // With a speed as the hero, the Words row is back and carries the comparison itself.
        var timed = totals
        timed.add(said(400, seconds: 160), at: now - 2 * day, calendar: calendar)
        let fast = page(timed, taught: 1)
        #expect(fast.rows.map(\.key) == ["Words", "Dictations", "Code names", "Taught"])
        #expect(fast.rows.first?.note == "first week")
        #expect(fast.weekNote == nil)
        #expect(full.todayWords == "300 words")
        // A first day: today is the whole week, already said by the hero and the words line.
        var firstDay = DailyTotals()
        firstDay.add(said(212), at: now, calendar: calendar)
        #expect(page(firstDay).todayWords == nil)
    }

    @Test("In the first week the since line doesn't repeat the week's words")
    func sinceInFirstWeek() {
        var totals = DailyTotals()
        totals.add(said(661), at: now - 6 * day, calendar: calendar)
        totals.add(said(713), at: now, calendar: calendar)
        #expect(page(totals).totalWords == nil)
        #expect(page(totals).talked == "talked on 2 of 7 days")
        totals.add(said(10), at: now - 20 * day, calendar: calendar)
        #expect(page(totals).totalWords == "1,384 words")
    }

    @Test("The key is one row where it fits, a shorter row beside a short tape, else one item a line, never cut")
    func keyFits() {
        #expect(InsightsPage.key.cells == 73)
        #expect(InsightsPage.compactKey.cells <= 56)
        #expect(InsightsPage.key(room: 73) == InsightsPage.key)
        #expect(InsightsPage.key(room: 60) == InsightsPage.compactKey)
        #expect(InsightsPage.key(room: 40) == .init(items: InsightsPage.key.items, oneRow: false))
        // The narrowest window's 34 columns: "a wider gap is a day off" doesn't fit beside its marks.
        #expect(InsightsPage.key(room: 34) == .init(items: InsightsPage.compactKey.items, oneRow: false))
        #expect(InsightsPage.key(room: 34).cells <= 34)
    }

    @Test("Each tape line prints its first day and its words, reads as one VoiceOver item, and names each day")
    func lines() {
        var totals = DailyTotals()
        // Today is Friday 15 January: lines run Saturday to Friday.
        totals.add(said(1200), at: now - 16 * day, calendar: calendar)  // Wed 30 Dec, the first day
        totals.add(said(100), at: now - 14 * day, calendar: calendar)  // Fri 1 Jan
        for _ in 0..<14 { totals.add(said(57), at: now - 3 * day, calendar: calendar) }  // Tue 12 Jan
        totals.add(said(1), at: now, calendar: calendar)
        let lines = page(totals).lines
        #expect(lines.map(\.label) == ["30 Dec", "2 Jan", "This week"])
        #expect(lines.map(\.words) == ["1,300", "0", "799"])
        #expect(
            lines.map(\.spoken) == [
                "Week of 30 December, 1,300 words, talked on 2 days", "Week of 2 January, no words",
                "This week, 799 words, talked on 2 days",
            ])
        #expect(
            lines.last?.days.map(\.tip) == [
                "Tue 12 Jan · 798 words · 14 dictations", "Fri 15 Jan · 1 word · 1 dictation",
            ])
        #expect(lines.last?.days.last?.mark.isToday == true)
    }

    @Test("Apps this week by dictations, most first, five at most")
    func apps() {
        var totals = DailyTotals()
        for (app, count) in [("a", 1), ("b", 6), ("c", 3), ("d", 2), ("e", 4), ("f", 5)] {
            for _ in 0..<count { totals.add(said(5, app: "com.example.\(app)"), at: now - day, calendar: calendar) }
        }
        totals.add(said(5, app: "com.example.a"), at: now - 9 * day, calendar: calendar)
        totals.add(said(5, app: nil), at: now, calendar: calendar)
        let apps = page(totals).apps
        #expect(
            apps.map(\.bundleID) == [
                "com.example.b", "com.example.f", "com.example.e", "com.example.c", "com.example.d",
            ])
        #expect(apps.first?.dictations == "6")
    }

    @Test("Before the first word there's nothing to print, and the hint names the user's own key")
    func nothingYet() {
        #expect(page(DailyTotals()).isEmpty)
        #expect(page(DailyTotals()).apps.isEmpty)
        #expect(InsightsPage.nothingYet(key: "Left ⌥") == "Nothing yet. Hold Left ⌥ and talk; your days print here.")
        #expect(InsightsPage.nothingYet(key: nil) == "Nothing yet. Your days print here.")
    }

    @Test("The page's wider line keeps a busy week's full dashes that Home's column shortens")
    func widerLine() {
        var totals = DailyTotals()
        for back in 0..<7 { totals.add(said(3000 + 100 * back), at: now - Double(back) * day, calendar: calendar) }
        // Seven 10-cell dashes and 6 cells between them: 76.
        let wide = InsightsPage(totals, taught: 0, now: now, calendar: calendar, locale: locale, tapeWidest: 76)
        #expect(wide.lines.last?.days.first?.mark.cells == 10)
        #expect(page(totals).lines.last?.days.first?.mark.cells == 6)
    }

    @Test func firstHopDoesNotPrintAMilestone() {
        var totals = DailyTotals()
        totals.add(said(10_000), at: now - 60, calendar: calendar)
        #expect(page(totals).celebration == 10_000)
        #expect(page(totals).milestone == nil)
        let tomorrow = InsightsPage(totals, taught: 0, now: now + day, calendar: calendar, locale: locale)
        #expect(tomorrow.celebration == nil)
    }

    @Test("The milestone shows only on the day the running total passes it")
    func milestone() {
        var totals = DailyTotals()
        totals.add(said(99_500), at: now - 3 * day, calendar: calendar)
        #expect(page(totals).milestone == nil)
        // Today takes it from 99,500 to 100,200: crossed today.
        totals.add(said(700), at: now - 60, calendar: calendar)
        #expect(page(totals).milestone == "100,000")
        // The day after, with more words, the moment's gone.
        let tomorrow = InsightsPage(totals, taught: 0, now: now + day, calendar: calendar, locale: locale)
        #expect(tomorrow.milestone == nil)
        var more = totals
        more.add(said(300), at: now + day, calendar: calendar)
        #expect(InsightsPage(more, taught: 0, now: now + day, calendar: calendar, locale: locale).milestone == nil)
    }

    @Test("A day that jumps past two milestones shows the bigger one; then each million")
    func milestoneJump() {
        var totals = DailyTotals()
        totals.add(said(240_000), at: now - 2 * day, calendar: calendar)
        totals.add(said(270_000), at: now - 60, calendar: calendar)
        #expect(page(totals).milestone == "500,000")
        #expect(page(totals).celebration == 500_000)
        #expect(InsightsPage.milestone(before: 950_000, after: 1_000_000) == 1_000_000)
        #expect(InsightsPage.milestone(before: 1_000_000, after: 1_999_999) == nil)
        #expect(InsightsPage.milestone(before: 1_999_999, after: 3_100_000) == 3_000_000)
        #expect(InsightsPage.milestone(before: 0, after: 99_999) == nil)
        #expect(InsightsPage.milestone(before: 99_999, after: 100_000) == 100_000)
    }
}
