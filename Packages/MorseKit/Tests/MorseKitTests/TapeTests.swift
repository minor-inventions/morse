import Foundation
import Testing

@testable import MorseShell

@Suite("Your days as Morse tape")
struct TapeTests {
    // 2027-01-15 20:00 UTC, a Friday: noon in Los Angeles.
    let now = Date(timeIntervalSince1970: 1_800_043_200)
    let day: TimeInterval = 86400

    var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        return calendar
    }

    /// `words` dictated `daysAgo` days before today.
    private func totals(_ days: [(daysAgo: Int, words: Int)]) -> DailyTotals {
        var totals = DailyTotals()
        for (daysAgo, words) in days {
            let dictation = DailyTotals.Dictation(
                text: Array(repeating: "word", count: words).joined(separator: " "), seconds: 0, changes: [],
                bundleID: nil, secureInput: false, passwordField: false)
            totals.add(dictation, at: now - Double(daysAgo) * day, calendar: calendar)
        }
        return totals
    }

    /// Each line as text: "." a dot, "=" a cell of dash, a space an empty cell; today's mark
    /// is "*" or "#".
    private func picture(_ totals: DailyTotals) throws -> [String] {
        let summary = try #require(InsightsSummary(totals, now: now, calendar: calendar))
        return summary.tape.lines.map { line in
            var text = ""
            for mark in line {
                text += String(repeating: " ", count: mark.start - text.count)
                text += String(
                    repeating: mark.isToday ? (mark.cells == 1 ? "*" : "#") : (mark.cells == 1 ? "." : "="),
                    count: mark.cells)
            }
            return text
        }
    }

    @Test("The first day is one mark, today's")
    func firstDay() throws {
        #expect(try picture(totals([(0, 212)])) == ["*"])
    }

    @Test("Under 600 words is a dot, more a dash of 3 to 10 cells growing to the busiest day; a day off adds 2 cells")
    func rule() throws {
        let week = totals([
            (6, 300),  // a dot
            // 5 days ago: off
            (4, 2400),  // the busiest day: 10 cells
            (3, 1200),  // 3 + 7 × 600 / 1800 = 5.3: 5 cells
            (2, 600),  // the lightest dash: 3 cells
            // yesterday: off
            (0, 599),  // today, a dot
        ])
        #expect(try picture(week) == [".   ========== ===== ===   *"])
    }

    @Test("A line is 7 days, the last ending today; the first starts on the day counting began")
    func lines() throws {
        // Today is Friday 15 January: lines run Saturday to Friday.
        let days = totals([
            (16, 100),  // Wed 30 Dec, the first day: its line runs Sat 26 Dec – Fri 1 Jan
            (14, 100),  // Fri 1 Jan, after a day off
            // Sat 2 – Fri 8 Jan: nothing, an empty line
            (5, 100),  // Sun 10 Jan, after a day off at the line's start
            (0, 100),  // today, after 4 days off
        ])
        #expect(try picture(days) == [".   .", "", "  .         *"])
    }

    @Test("A busy week shortens every dash until its line fits Home's column")
    func busyWeek() throws {
        // Seven heavy days would take 7 × 10 + 6 = 76 cells; at most 48 fit, so the longest
        // dash is 6.
        let week = totals((0..<7).map { (daysAgo: $0, words: 3000 + 100 * $0) })
        #expect(try picture(week) == ["====== ====== ====== ====== ====== ====== #####"])
    }

    @Test("Under the tape: every word since the first day, and the days talked")
    func sinceTheStart() throws {
        let days = totals([(40, 9000), (16, 1200), (16, 14), (3, 0), (0, 212)])
        let summary = try #require(InsightsSummary(days, now: now, calendar: calendar))
        #expect(summary.totalWords == 10426)
        // A dictation with no words isn't a day talked.
        #expect(summary.talkedDays == 3)
        #expect(summary.since == calendar.date(from: DateComponents(year: 2026, month: 12, day: 6)))
    }
}
