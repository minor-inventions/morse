import Foundation

/// Your days since counting began, written as Morse code (spec #251): one line per 7 days,
/// the last ending today. A light day is a dot, a heavier day a longer dash, a day off a gap.
public struct Tape: Equatable, Sendable {
    /// One day's mark, in cells from the line's start.
    public struct Mark: Equatable, Sendable {
        public let start: Int
        public let cells: Int
        /// Drawn in the "now" color, today's only.
        public let isToday: Bool
        /// The day it stands for: "2027-01-15".
        let date: String
    }

    /// Oldest first; the last line ends today.
    public let lines: [[Mark]]

    /// A day under this many words is a dot.
    static let dashFrom = 600
    /// A dash's length in cells, from the lightest dash to the busiest day's.
    static let dashCells = 3...10
    /// Cells between two days, and the more for each day off between them.
    static let between = 1
    static let perDayOff = 2
    /// The most cells a line takes on Home: its 200-point column holds 55, less the companion's 7
    /// after this week's line. A busy week shortens every dash until its line fits; 7 days of
    /// the shortest dash take 27. The Insights page passes its own.
    public static let widest = 48
    /// The longest a line can be at the shortest dash: 7 days of 3 cells, a cell between each.
    /// Any week fits in this many cells.
    public static let shortest = 7 * dashCells.lowerBound + 6 * between

    /// `widest`: the most cells a line may take.
    public init(_ totals: DailyTotals, today: Date, calendar: Calendar, widest: Int = Tape.widest) {
        lines =
            stride(from: Self.dashCells.upperBound, through: Self.dashCells.lowerBound, by: -1)
            .lazy.map { Self.lines(totals, today: today, calendar: calendar, longest: $0) }
            .first { $0.allSatisfy { ($0.last.map { $0.start + $0.cells } ?? 0) <= widest } }
            ?? Self.lines(totals, today: today, calendar: calendar, longest: Self.dashCells.lowerBound)
    }

    private static func lines(_ totals: DailyTotals, today: Date, calendar: Calendar, longest: Int) -> [[Mark]] {
        let words = Dictionary(totals.days.map { ($0.date, $0.words) }, uniquingKeysWith: +)
        let busiest = words.values.max() ?? 0
        let todayKey = DailyTotals.key(today, calendar: calendar)
        let firstKey = totals.firstTalked?.date ?? todayKey
        let first = DailyTotals.date(firstKey, calendar: calendar) ?? today
        let span = calendar.dateComponents([.day], from: calendar.startOfDay(for: first), to: today).day ?? 0
        return (0...max(0, span) / 7).reversed().map { weeksBack in
            var line: [Mark] = []
            var cell = 0
            var daysOff = 0
            for back in (0..<7).reversed() {
                let date = calendar.date(byAdding: .day, value: -(7 * weeksBack + back), to: today) ?? today
                let key = DailyTotals.key(date, calendar: calendar)
                // Before counting began there's no day to be off.
                guard key >= firstKey else { continue }
                let count = words[key] ?? 0
                guard count > 0 else {
                    daysOff += 1
                    continue
                }
                if !line.isEmpty { cell += Self.between }
                cell += Self.perDayOff * daysOff
                daysOff = 0
                let cells = Self.cells(count, busiest: busiest, longest: longest)
                line.append(Mark(start: cell, cells: cells, isToday: key == todayKey, date: key))
                cell += cells
            }
            return line
        }
    }

    static func cells(_ words: Int, busiest: Int, longest: Int = dashCells.upperBound) -> Int {
        guard words >= dashFrom else { return 1 }
        guard busiest > dashFrom else { return longest }
        let share = Double(words - dashFrom) / Double(busiest - dashFrom)
        return dashCells.lowerBound + Int((share * Double(longest - dashCells.lowerBound)).rounded())
    }
}
