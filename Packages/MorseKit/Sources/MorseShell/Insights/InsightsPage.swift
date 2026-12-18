import Foundation

/// The Insights page's readout (spec #251, board P1–P4), printed from the daily counts: never a
/// recount of history. Every number comes ready to print, grouped the user's way; the app only
/// lays the strings on its grid. A week is today and the 6 days before it.
public struct InsightsPage: Equatable, Sendable {
    /// One line of tape: 7 days, the last ending today.
    public struct Line: Equatable, Sendable {
        /// "3 Dec", the line's first day counted, or "This week".
        public let label: String
        public let words: String
        public let isThisWeek: Bool
        /// What VoiceOver reads for the line: "Week of 3 December, 8,034 words, talked on 6 days".
        public let spoken: String
        public let days: [Day]
    }

    /// One mark, and what pointing at it says: "Tue 8 Dec · 1,240 words · 14 dictations".
    public struct Day: Equatable, Sendable {
        public let mark: Tape.Mark
        public let tip: String
        /// The start of that day.
        public let date: Date
    }

    public struct App: Equatable, Sendable {
        public let bundleID: String
        public let dictations: String
    }

    /// The key under the tape: what a dot, a dash and a gap mean, each with its sample marks.
    public struct KeyItem: Equatable, Sendable {
        public let marks: [Tape.Mark]
        public let text: String

        /// Its marks, a cell, then its text.
        public var cells: Int { (marks.map { $0.start + $0.cells }.max() ?? 0) + 1 + text.count }
    }

    /// A key's items, and whether they sit on one row (`Key.spacing` cells apart) or one a line.
    public struct Key: Equatable, Sendable {
        public let items: [KeyItem]
        public let oneRow: Bool

        public init(items: [KeyItem], oneRow: Bool) {
            self.items = items
            self.oneRow = oneRow
        }

        /// Cells between items on one row.
        public static let spacing = 4
        /// One item a line, its text starts this many cells after its marks' start.
        public static let legend = 13
        /// Its width: the row's, or one item a line, the marks' column and the longest text.
        public var cells: Int {
            oneRow
                ? items.reduce(0) { $0 + $1.cells } + Self.spacing * max(0, items.count - 1)
                : Self.legend + (items.map(\.text.count).max() ?? 0)
        }
    }

    private static func marks(_ spans: (Int, Int)...) -> [Tape.Mark] {
        spans.map { Tape.Mark(start: $0.0, cells: $0.1, isToday: false, date: "") }
    }

    /// Board P1's key, on one row under a long tape.
    public static let key = Key(
        items: [
            KeyItem(marks: marks((0, 1)), text: "a light day"),
            KeyItem(marks: marks((0, 3), (4, 7)), text: "more words"),
            KeyItem(marks: marks((0, 1), (4, 1)), text: "a wider gap is a day off"),
        ], oneRow: true)

    /// The same key, short enough to sit on one row under a single line beside the apps.
    public static let compactKey = Key(
        items: [
            KeyItem(marks: marks((0, 1)), text: "light day"),
            KeyItem(marks: marks((0, 2), (3, 5)), text: "more words"),
            KeyItem(marks: marks((0, 1), (4, 1)), text: "day off"),
        ], oneRow: true)

    /// The key for `room` cells: board P1's on one row where it fits, else the compact one,
    /// else P1's one item a line, else (the narrowest window) the compact one an item a line.
    public static func key(room: Int) -> Key {
        let stacked = Key(items: key.items, oneRow: false)
        return [key, compactKey, stacked].first { $0.cells <= room } ?? Key(items: compactKey.items, oneRow: false)
    }

    /// A line of the week's block: "Words  9,480  up 18% from 8,034".
    public struct Row: Equatable, Sendable {
        public let key: String
        public let value: String
        public let note: String
    }

    /// How many apps the page lists.
    public static let shownApps = 5

    /// Nothing dictated yet: the page prints only the hint and an empty line.
    public let isEmpty: Bool
    /// Oldest first.
    public let lines: [Line]
    /// This week's apps by dictations, most first.
    public let apps: [App]
    /// "Sat 9 – Fri 15 Jan": this week, or since the first day when that's later.
    public let range: String
    public let words: String
    /// "up 18% from 8,034", "down 12% from 8,034" or "first week".
    public let comparison: String
    public let dictations: String
    /// "11 of them today".
    public let dictationsToday: String
    public let codeNames: String
    /// Words taught in the Dictionary, and "words" or "word" after them.
    public let taught: String
    public let taughtNoun: String
    /// Today's mark on its own, nil before a word today; "1,100 words" beside it, nil when
    /// there's nothing today or the week is only today.
    public let today: Tape.Mark?
    public let todayWords: String?
    /// Nil under 2 minutes of this week's recordings (`InsightsSummary.timedAtLeast`).
    public let wordsPerMinute: Int?
    /// The big number: the speed, or this week's words before there is one (as the card).
    public let hero: String
    /// "words a minute" or "words this week".
    public let heroLabel: String
    /// Under the hero, broken where the page breaks it: "Measured from 62 min 22 s\nof your
    /// speech this week.", or before a speed, when it shows and how far along it is.
    public let measured: String
    /// This week's lines: dictations always; words when the hero is the speed (else the hero
    /// says them); code names and taught when not 0.
    public let rows: [Row]
    /// Beside the range when the Words row is left out: its comparison, "first week".
    public let weekNote: String?
    /// "Since 1 Sep", "100,214 words", "talked on 74 of 107 days". No total in the first week,
    /// where it's this week's words again.
    public let since: String
    public let totalWords: String?
    public let talked: String
    /// "100,000" on the day the running total passes a milestone (board P5), else nil: the
    /// page lifts "crossed 100,000 today" beside the companion that day only.
    public let milestone: String?
    /// The first, smaller hop has no printed milestone.
    public let celebration: Int?

    public init(
        _ totals: DailyTotals, taught: Int, now: Date = .now, calendar: Calendar = .current,
        locale: Locale = .current, tapeWidest: Int = Tape.widest
    ) {
        let today = calendar.startOfDay(for: now)
        func back(_ days: Int) -> Date { calendar.date(byAdding: .day, value: -days, to: today) ?? today }
        func number(_ value: Int) -> String { value.formatted(.number.locale(locale)) }
        let first = totals.firstTalked.flatMap { DailyTotals.date($0.date, calendar: calendar) } ?? today
        let start = max(back(6), first)
        let week = totals.days(from: back(6), through: today, calendar: calendar)
        let todays = totals.days(from: today, through: today, calendar: calendar).first
        let thisWeek = week.reduce(0) { $0 + $1.words }
        let lastWeek = totals.days(from: back(13), through: back(7), calendar: calendar).reduce(0) { $0 + $1.words }

        range = Self.range(from: start, to: today, calendar: calendar, locale: locale)
        words = number(thisWeek)
        // Counting that began 6 days ago is this week's first day: still the first week.
        let firstWeek = first >= back(6)
        if firstWeek {
            comparison = "first week"
        } else if lastWeek == 0 {
            comparison = "none the week before"
        } else {
            let change = Int((Double(thisWeek - lastWeek) / Double(lastWeek) * 100).rounded())
            comparison =
                change > 0
                ? "up \(change)% from \(number(lastWeek))"
                : change < 0 ? "down \(-change)% from \(number(lastWeek))" : "the same as the week before"
        }
        let dictationCount = week.reduce(0) { $0 + $1.dictations }
        dictations = number(dictationCount)
        let todayCount = todays?.dictations ?? 0
        dictationsToday =
            todayCount == 0
            ? "none today" : todayCount == dictationCount ? "all today" : "\(number(todayCount)) of them today"
        codeNames = number(week.reduce(0) { $0 + $1.codeNames })
        self.taught = number(taught)
        taughtNoun = taught == 1 ? "word" : "words"
        let tape = Tape(totals, today: today, calendar: calendar, widest: tapeWidest)
        isEmpty = totals.firstTalked == nil
        let byDate = Dictionary(totals.days.map { ($0.date, $0) }, uniquingKeysWith: { $1 })
        lines = tape.lines.enumerated().map { row, marks in
            let end = back(7 * (tape.lines.count - 1 - row))
            let lineStart = max(calendar.date(byAdding: .day, value: -6, to: end) ?? end, first)
            let days = totals.days(from: lineStart, through: end, calendar: calendar)
            let sum = days.reduce(0) { $0 + $1.words }
            let talkedOn = days.count { $0.words > 0 }
            let thisWeek = row == tape.lines.count - 1
            let long = Date.VerbatimFormatStyle(
                format: "\(day: .defaultDigits) \(month: .wide)", locale: locale, timeZone: calendar.timeZone,
                calendar: calendar)
            let name = thisWeek ? "This week" : "Week of \(lineStart.formatted(long))"
            let wordsSaid = "\(number(sum)) \(sum == 1 ? "word" : "words")"
            return Line(
                label: thisWeek ? "This week" : Self.day(lineStart, calendar: calendar, locale: locale, weekday: false),
                words: number(sum), isThisWeek: thisWeek,
                spoken: sum == 0
                    ? "\(name), no words"
                    : "\(name), \(wordsSaid), talked on \(talkedOn) \(talkedOn == 1 ? "day" : "days")",
                days: marks.map { mark in
                    let saved = byDate[mark.date]
                    let date = DailyTotals.date(mark.date, calendar: calendar) ?? today
                    let w = saved?.words ?? 0
                    let d = saved?.dictations ?? 0
                    let tip = [
                        Self.day(date, calendar: calendar, locale: locale, weekday: true),
                        "\(number(w)) \(w == 1 ? "word" : "words")",
                        "\(number(d)) \(d == 1 ? "dictation" : "dictations")",
                    ]
                    return Day(mark: mark, tip: tip.joined(separator: " · "), date: date)
                })
        }
        var byApp: [String: Int] = [:]
        for day in week { byApp.merge(day.apps, uniquingKeysWith: +) }
        apps = byApp.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
            .prefix(Self.shownApps).map { App(bundleID: $0.key, dictations: number($0.value)) }
        self.today = tape.lines.last?.last.flatMap {
            $0.isToday ? Tape.Mark(start: 0, cells: $0.cells, isToday: true, date: $0.date) : nil
        }
        let todayCountWords = todays?.words ?? 0
        // Nothing today, or nothing but today (the hero and the words line say it already).
        todayWords =
            todayCountWords == 0 || todayCountWords == thisWeek
            ? nil : "\(number(todayCountWords)) \(todayCountWords == 1 ? "word" : "words")"
        let codeNameCount = week.reduce(0) { $0 + $1.codeNames }
        let seconds = week.reduce(0) { $0 + $1.seconds }
        let timedWords = week.reduce(0) { $0 + $1.timedWords }
        wordsPerMinute =
            seconds < InsightsSummary.timedAtLeast ? nil : Int((Double(timedWords) / seconds * 60).rounded())
        // When the hero is this week's words, a Words row would print them a third time (with
        // the tape's "This week"): its comparison moves beside the range instead.
        weekNote = wordsPerMinute == nil ? comparison : nil
        rows =
            (wordsPerMinute == nil ? [] : [Row(key: "Words", value: words, note: comparison)])
            + [Row(key: "Dictations", value: dictations, note: dictationsToday)]
            + (codeNameCount == 0 ? [] : [Row(key: "Code names", value: codeNames, note: "spelled right")])
            + (taught == 0 ? [] : [Row(key: "Taught", value: self.taught, note: taughtNoun)])

        if let wordsPerMinute {
            hero = number(wordsPerMinute)
            heroLabel = "words a minute"
            measured = "Measured from \(InsightsSummary.length(seconds))\nof your speech this week."
        } else {
            hero = words
            heroLabel = "\(thisWeek == 1 ? "word" : "words") this week"
            measured =
                InsightsSummary.speedShows + (InsightsSummary.progress(seconds).map { "\n\($0)" } ?? "")
        }

        since = "Since \(Self.day(first, calendar: calendar, locale: locale, weekday: false))"
        let total = totals.days.reduce(0) { $0 + $1.words }
        totalWords = firstWeek ? nil : "\(number(total)) \(total == 1 ? "word" : "words")"
        let before = totals.days.filter { (DailyTotals.date($0.date, calendar: calendar) ?? today) < today }
            .reduce(0) { $0 + $1.words }
        let crossed = Self.milestone(before: before, after: total)
        milestone = crossed.map(number)
        celebration = crossed ?? (before < 10_000 && total >= 10_000 ? 10_000 : nil)
        let talkedDays = totals.days.count { $0.words > 0 }
        let span = (calendar.dateComponents([.day], from: first, to: today).day ?? 0) + 1
        talked = "talked on \(number(talkedDays)) of \(number(span)) \(span == 1 ? "day" : "days")"
    }

    /// The biggest milestone a day took the running total past, `before` < it ≤ `after`:
    /// 100,000, 250,000, 500,000, then each million.
    public static func milestone(before: Int, after: Int) -> Int? {
        let million = 1_000_000
        let marks =
            [100_000, 250_000, 500_000] + (after >= million ? Array(1...(after / million)).map { $0 * million } : [])
        return marks.last { before < $0 && $0 <= after }
    }

    /// The empty page's line, with the user's dictation key: "Hold Left ⌥ and talk".
    public static func nothingYet(key: String?) -> String {
        guard let key else { return "Nothing yet. Your days print here." }
        return "Nothing yet. Hold \(key) and talk; your days print here."
    }

    /// "Thu 10 – Wed 16 Dec", the month once at the end unless the range crosses one.
    static func range(from start: Date, to end: Date, calendar: Calendar, locale: Locale) -> String {
        let sameMonth = calendar.isDate(start, equalTo: end, toGranularity: .month)
        let last = day(end, calendar: calendar, locale: locale, weekday: true)
        if calendar.isDate(start, inSameDayAs: end) { return last }
        let firstStyle =
            sameMonth
            ? Date.VerbatimFormatStyle(
                format: "\(weekday: .abbreviated) \(day: .defaultDigits)", locale: locale,
                timeZone: calendar.timeZone, calendar: calendar)
            : nil
        let first =
            firstStyle.map { start.formatted($0) } ?? day(start, calendar: calendar, locale: locale, weekday: true)
        return "\(first) – \(last)"
    }

    /// "Wed 16 Dec", or "16 Dec": the printout puts the day first in any language.
    static func day(_ date: Date, calendar: Calendar, locale: Locale, weekday: Bool) -> String {
        let style =
            weekday
            ? Date.VerbatimFormatStyle(
                format: "\(weekday: .abbreviated) \(day: .defaultDigits) \(month: .abbreviated)", locale: locale,
                timeZone: calendar.timeZone, calendar: calendar)
            : Date.VerbatimFormatStyle(
                format: "\(day: .defaultDigits) \(month: .abbreviated)", locale: locale,
                timeZone: calendar.timeZone, calendar: calendar)
        return date.formatted(style)
    }
}
