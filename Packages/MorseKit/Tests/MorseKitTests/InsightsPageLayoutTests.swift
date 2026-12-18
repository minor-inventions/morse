import Foundation
import Testing

@testable import MorseShell
@testable import MorseSpeech

@Suite("How the Insights page fits its window")
struct InsightsPageLayoutTests {
    typealias Layout = InsightsLayout

    // The window's widths in columns, after the 200-pt sidebar, the page's 40 + 32 pt margins
    // and 8.4-pt cells: 560 pt (its least), 1100 pt (its default) and 1500 pt.
    let narrowest = 34
    let normal = 98
    let wide = 146

    // 2027-01-15 20:00 UTC, a Friday: noon in Los Angeles.
    let now = Date(timeIntervalSince1970: 1_800_043_200)
    var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        return calendar
    }

    @Test("At the narrowest window each week's label goes above its marks, which get the whole column")
    func narrowestStacks() {
        let layout = Layout(columns: narrowest)
        #expect(layout.stacksTape)
        #expect(!layout.isRoomy && !layout.isSpread)
        #expect(layout.tapeWidest == narrowest - Layout.companion)
        #expect(layout.tapeWidest >= Tape.shortest)
    }

    @Test("The default and wide windows keep their layout and tape widths")
    func defaultAndWideUnchanged() {
        let normal = Layout(columns: normal)
        #expect(!normal.stacksTape && normal.isRoomy && !normal.isSpread)
        #expect(normal.tapeWidest == Tape.widest)
        let wide = Layout(columns: wide)
        #expect(!wide.stacksTape && wide.isSpread)
        #expect(wide.pane == 94)
        #expect(wide.tapeWidest == 70)
        #expect(Layout(columns: 400).columns == Layout.measure)
    }

    @Test("Between the narrowest and roomy the tape gets the room it has, not Home's 48 cells")
    func realRoom() {
        // 60 columns: 60 - 19 label - 5 companion = 36.
        let layout = Layout(columns: 60)
        #expect(!layout.stacksTape)
        #expect(layout.tapeWidest == 36)
        // Just roomy, the apps beside leave less than Home's 48 too.
        #expect(
            Layout(columns: Layout.roomy).tapeWidest == Layout.roomy - Layout.label - Layout.companion - Layout.apps - 2
        )
        // Never below the shortest line any week fits in.
        #expect(Layout(columns: 10).tapeWidest == Tape.shortest)
    }

    @Test("Sixteen busy weeks all fit the narrowest window, companion and all")
    func sixteenWeeksFit() {
        var totals = DailyTotals()
        for back in 0..<(16 * 7) {
            let text = Array(repeating: "word", count: 700 + (back * 37) % 2500).joined(separator: " ")
            let said = DailyTotals.Dictation(
                text: text, seconds: 0, changes: [], bundleID: nil, secureInput: false, passwordField: false)
            totals.add(said, at: now - Double(back) * 86400, calendar: calendar)
        }
        let layout = Layout(columns: narrowest)
        let page = InsightsPage(
            totals, taught: 0, now: now, calendar: calendar, locale: Locale(identifier: "en_US"),
            tapeWidest: layout.tapeWidest)
        #expect(page.lines.count >= 16)
        for line in page.lines {
            let end = line.days.last.map { $0.mark.start + $0.mark.cells } ?? 0
            #expect(end + (line.isThisWeek ? Layout.companion : 0) <= narrowest)
        }
    }

    private func texts(_ rows: [[Layout.Run]]) -> [[String]] { rows.map { $0.map(\.text) } }

    @Test("A line that fits stays one row, each piece at its column, exactly as it was printed")
    func oneRow() {
        let rows = Layout.flow(
            [.init("Dictations"), .init("111", column: 12), .init("33 of them today", column: 19)], width: 62,
            indent: 12)
        #expect(
            rows == [
                [
                    .init(piece: 0, text: "Dictations", start: 0),
                    .init(piece: 1, text: "111", start: 12, anchored: true),
                    .init(piece: 2, text: "33 of them today", start: 19, anchored: true),
                ]
            ])
        // A value wider than its column pushes the note on, a cell after it.
        let wide = Layout.flow(
            [.init("Words"), .init("1234567890", column: 12), .init("up", column: 19, gap: 1)], width: 62)
        #expect(wide.first?.last == .init(piece: 2, text: "up", start: 23, gap: 1))
        // A gap in cells, and a joiner printed between.
        let since = Layout.flow(
            [.init("Since 2 Sep"), .init("125,855 words", gap: 3), .init("first", joiner: " · ")], width: 62)
        #expect(since.first?.map(\.start) == [0, 14, 27])
        #expect(since.first?.map(\.gap) == [0, 3, 0])
        #expect(texts(since) == [["Since 2 Sep", "125,855 words", " · first"]])
    }

    @Test("A piece that doesn't fit goes to the next row whole, indented, its joiner dropped")
    func wrapsWhole() {
        let header = Layout.flow(
            [.init("This week"), .init("Fri 11 – Thu 17 Dec", column: 12), .init("first week", joiner: " · ")],
            width: narrowest, indent: 12)
        #expect(texts(header) == [["This week", "Fri 11 – Thu 17 Dec"], ["first week"]])
        #expect(header[1].first?.start == 12)

        let row = Layout.flow(
            [.init("Dictations"), .init("111", column: 12), .init("33 of them today", column: 19)],
            width: narrowest, indent: 12)
        #expect(texts(row) == [["Dictations", "111"], ["33 of them today"]])
    }

    @Test("A piece too long for any row breaks at its spaces; a word wider than the row is never cut")
    func longPieces() {
        let speed = Layout.flow([.init(InsightsSummary.speedShows + " today")], width: narrowest)
        #expect(texts(speed) == [["Speed shows after 2 min of talking"], ["today"]])
        let word = Layout.flow([.init("Antidisestablishment")], width: 8)
        #expect(texts(word) == [["Antidisestablishment"]])
        #expect(Layout.flow([], width: 8).isEmpty)
    }

    @Test("Characters wider than the grid's cells wrap sooner")
    func advance() {
        // SF Mono 14 is 8.65 pt a character on an 8.4-pt grid: 34 characters take 35 cells.
        let line = Layout.flow([.init(InsightsSummary.speedShows)], width: narrowest, advance: 8.65 / 8.4)
        #expect(texts(line) == [["Speed shows after 2 min of"], ["talking"]])
        for run in line.flatMap({ $0 }) {
            #expect(run.start + Double(run.text.count) * 8.65 / 8.4 <= Double(narrowest))
        }
    }
}
