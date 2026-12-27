import Foundation
import Testing

@testable import MorseShell
@testable import MorseSpeech

@Suite("The share card")
struct ShareCardTests {
    // 2027-01-15 20:00 UTC, a Friday: noon in Los Angeles.
    let now = Date(timeIntervalSince1970: 1_800_043_200)
    let day: TimeInterval = 86400
    let locale = Locale(identifier: "en_US")

    var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        return calendar
    }

    private func said(
        _ words: Int, seconds: Double = 0, codeNames: Int = 0, app: String? = "com.mitchellh.ghostty",
        text: String? = nil
    ) -> DailyTotals.Dictation {
        DailyTotals.Dictation(
            text: text ?? Array(repeating: "word", count: words).joined(separator: " "), seconds: seconds,
            changes: (0..<codeNames).map { Change(source: "code-files", range: $0..<($0 + 1)) }, bundleID: app,
            secureInput: false, passwordField: false)
    }

    private func card(_ totals: DailyTotals, _ style: ShareCard.Style = .terminal) -> ShareCard.Printout? {
        ShareCard(totals, now: now, calendar: calendar)?.printout(style, calendar: calendar, locale: locale)
    }

    @Test("The card prints the board's copy: range with an en dash and year, speed, the week, code names, since")
    func copy() throws {
        var totals = DailyTotals()
        totals.add(said(1000), at: now - 30 * day, calendar: calendar)  // Wed 16 Dec, the first day
        totals.add(said(1000), at: now - 7 * day, calendar: calendar)  // the week before
        // This week: 1,180 words; 152 a minute over 62 min 22 s; 5 code names.
        totals.add(said(1180, seconds: 465.8, codeNames: 5), at: now - day, calendar: calendar)
        let printout = try #require(card(totals))
        #expect(printout.range == "Sat 9 – Fri 15 Jan 2027")
        #expect(printout.hero == "152")
        #expect(printout.heroLabel == "words a minute")
        #expect(printout.measured == "measured from my own speech")
        #expect(
            printout.facts == [
                ShareCard.Fact(number: "1,180", text: "words this week, up 18%"),
                ShareCard.Fact(number: "5", text: "code names spelled right"),
            ])
        #expect(printout.since == "Since 16 Dec")
        #expect(printout.total == "3,180 words")
        #expect(printout.talked == "on 3 days")
        #expect(ShareCard.prompt == "morse stats")
        #expect(ShareCard.tagline == "Open source. Runs on your Mac.")
        #expect(ShareCard.link == "github.com/minor-inventions/morse")
        #expect(ShareCard.shareText == "Made with Morse: https://github.com/minor-inventions/morse")
    }

    @Test("The card can't hold dictated text, app names or file names: everything it keeps is a number, date or mark")
    func numbersOnly() throws {
        var totals = DailyTotals()
        let secret = "ship the merger memo in ~/Documents/acquisition-plan.key"
        totals.add(
            said(0, seconds: 200, app: "com.secret.DealRoom", text: secret), at: now - 9 * day, calendar: calendar)
        totals.add(
            said(0, seconds: 200, codeNames: 2, app: "com.tinyspeck.slackmacgap", text: secret), at: now,
            calendar: calendar)
        let card = try #require(ShareCard(totals, now: now, calendar: calendar))

        // Walk every stored value: a String anywhere could carry text, a name or a path.
        func leaves(_ value: Any) -> [Any] {
            if value is Date { return [value] }
            let children = Mirror(reflecting: value).children
            return children.isEmpty ? [value] : children.flatMap { leaves($0.value) }
        }
        let stored = leaves(card)
        #expect(!stored.isEmpty)
        for value in stored {
            #expect(value is Int || value is Bool || value is Date, "the card keeps \(type(of: value))")
        }
        #expect(!card.tape.flatMap { $0 }.isEmpty, "the walk reached the tape's marks")
        let dump = String(describing: card) + String(describing: card.printout(calendar: calendar, locale: locale))
        for leak in ["merger", "acquisition", "Documents", "DealRoom", "slack", "ghostty"] {
            #expect(!dump.contains(leak))
        }
    }

    @Test(
        "Under 2 minutes of talking the card leads with the week's words, and a range across new year names both years")
    func noSpeedYet() throws {
        var totals = DailyTotals()
        let newYear = now - 12 * day  // Sun 3 Jan 2027
        totals.add(said(1), at: newYear - 5 * day, calendar: calendar)  // Tue 29 Dec 2026
        totals.add(said(212, seconds: 80, codeNames: 1), at: newYear, calendar: calendar)
        let printout = try #require(
            ShareCard(totals, now: newYear, calendar: calendar)?.printout(calendar: calendar, locale: locale))
        #expect(printout.range == "Tue 29 Dec 2026 – Sun 3 Jan 2027")
        #expect(printout.hero == "213")
        #expect(printout.heroLabel == "words this week")
        #expect(printout.measured == nil)
        #expect(printout.facts == [ShareCard.Fact(number: "1", text: "code name spelled right")])
        #expect(printout.talked == "on 2 days")
        #expect(ShareCard(DailyTotals(), now: now, calendar: calendar) == nil)
    }

    @Test("The Paper card prints P8's copy from the same numbers: its title, the time measured, since in full")
    func paperCopy() throws {
        var totals = DailyTotals()
        totals.add(said(1000), at: now - 30 * day, calendar: calendar)  // Wed 16 Dec, the first day
        totals.add(said(1000), at: now - 7 * day, calendar: calendar)
        // 3,742 s of speech this week: 62 min 22 s.
        totals.add(said(9480, seconds: 3742, codeNames: 318), at: now - day, calendar: calendar)
        let terminal = try #require(card(totals))
        let paper = try #require(card(totals, .paper))
        #expect(paper.title == "How fast I talk to my Mac")
        #expect(paper.range == terminal.range)
        #expect(paper.hero == terminal.hero)
        #expect(paper.heroLabel == "words a minute")
        #expect(paper.measured == "Measured from 62 min 22 s of my speech.")
        #expect(paper.facts == terminal.facts)
        #expect(paper.total == "11,480 words")
        #expect(paper.since == "since 16 December,")
        #expect(paper.talked == "on 3 days")
        #expect(terminal.title == "% morse stats")
    }

    @Test("Under a minute the Paper card counts seconds only, and without a speed its title doesn't promise one")
    func paperShortAndNoSpeed() throws {
        var totals = DailyTotals()
        totals.add(said(212, seconds: 80), at: now, calendar: calendar)
        let paper = try #require(card(totals, .paper))
        #expect(paper.title == "What I said to my Mac")
        #expect(paper.measured == nil)
        #expect(paper.heroLabel == "words this week")
        #expect(ShareCard.measured(seconds: 45) == "Measured from 45 s of my speech.")
        #expect(ShareCard.measured(seconds: 120) == "Measured from 2 min 0 s of my speech.")
        #expect(ShareCard.measured(seconds: 3742.4) == "Measured from 62 min 22 s of my speech.")
    }

    @Test("Without code names the card leaves their line out rather than print a 0")
    func noCodeNames() throws {
        var totals = DailyTotals()
        totals.add(said(212, seconds: 80), at: now, calendar: calendar)
        let slow = try #require(
            ShareCard(totals, now: now, calendar: calendar)?.printout(calendar: calendar, locale: locale))
        #expect(slow.facts.isEmpty)
        totals.add(said(9480, seconds: 3742), at: now - day, calendar: calendar)
        let fast = try #require(
            ShareCard(totals, now: now, calendar: calendar)?.printout(calendar: calendar, locale: locale))
        #expect(fast.facts.map(\.text) == ["words this week"])
    }
}
