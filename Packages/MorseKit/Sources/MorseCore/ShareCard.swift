import Foundation

/// What the share card shows (spec #251, board P7): numbers, dates and tape marks, nothing
/// else. It holds no string, so it can't be given what you said, an app's name or a file's;
/// the words on it are printed from these numbers and the fixed copy below.
public struct ShareCard: Equatable, Sendable {
    /// One day on the card's tape, in cells from its line's start.
    public struct Mark: Equatable, Sendable {
        public let start: Int
        public let cells: Int
        public let isToday: Bool
    }

    /// A number and what it counts: "1,180" "words this week, up 18%".
    public struct Fact: Equatable, Sendable {
        public let number: String
        public let text: String

        public init(number: String, text: String) {
            self.number = number
            self.text = text
        }
    }

    /// The card's words, ready to draw.
    public struct Printout: Equatable, Sendable {
        /// "Sat 9 – Fri 15 Jan 2027".
        public let range: String
        /// The speed, or this week's words under 2 minutes of talking.
        public let hero: String
        /// "words a minute", or "words this week".
        public let heroLabel: String
        /// Under the speed; nil without one.
        public let measured: String?
        public let facts: [Fact]
        /// "Since 1 Sep", "100,214 words", "on 74 days".
        public let since: String
        public let total: String
        public let talked: String
    }

    public static let prompt = "morse stats"
    public static let tagline = "Open source. Runs on your Mac."
    public static let link = "github.com/minor-inventions/morse"
    /// The card's tape is at most this many cells before the companion.
    public static let widest = 52
    /// The most tape lines a card holds; past them the oldest lines are left off.
    public static let mostLines = 36

    /// This week's first day (or the first day counted, when that's later) and today.
    public let from: Date
    public let through: Date
    public let wordsPerMinute: Int?
    public let weekWords: Int
    /// Words in the 7 days before this week.
    public let lastWeekWords: Int
    public let codeNames: Int
    public let since: Date
    public let totalWords: Int
    public let talkedDays: Int
    /// Oldest first, the last line ending today.
    public let tape: [[Mark]]

    /// Nil when nothing was dictated in the last 7 days: there's no week to show.
    public init?(_ totals: DailyTotals, now: Date = .now, calendar: Calendar = .current) {
        guard let summary = InsightsSummary(totals, now: now, calendar: calendar) else { return nil }
        let today = calendar.startOfDay(for: now)
        through = today
        from = max(calendar.date(byAdding: .day, value: -6, to: today) ?? today, summary.since)
        wordsPerMinute = summary.wordsPerMinute
        weekWords = summary.thisWeek
        lastWeekWords = summary.lastWeek
        codeNames = summary.codeNames
        since = summary.since
        totalWords = summary.totalWords
        talkedDays = summary.talkedDays
        tape = Tape(totals, today: today, calendar: calendar, widest: Self.widest).lines
            .suffix(Self.mostLines)
            .map { $0.map { Mark(start: $0.start, cells: $0.cells, isToday: $0.isToday) } }
    }

    public func printout(calendar: Calendar = .current, locale: Locale = .current) -> Printout {
        func number(_ value: Int) -> String { value.formatted(.number.locale(locale)) }
        func words(_ count: Int) -> String { count == 1 ? "word" : "words" }
        var week = "\(words(weekWords)) this week"
        if lastWeekWords > 0 {
            let change = Int((Double(weekWords - lastWeekWords) / Double(lastWeekWords) * 100).rounded())
            week +=
                change > 0 ? ", up \(change)%" : change < 0 ? ", down \(-change)%" : ", the same as the week before"
        }
        let codes = Fact(
            number: number(codeNames), text: "\(codeNames == 1 ? "code name" : "code names") spelled right")
        let year = Date.VerbatimFormatStyle(
            format: "\(year: .defaultDigits)", locale: locale, timeZone: calendar.timeZone, calendar: calendar)
        let sameYear = calendar.isDate(from, equalTo: through, toGranularity: .year)
        let range =
            sameYear
            ? "\(InsightsPage.range(from: from, to: through, calendar: calendar, locale: locale)) \(through.formatted(year))"
            : "\(InsightsPage.day(from, calendar: calendar, locale: locale, weekday: true)) \(from.formatted(year)) – "
                + "\(InsightsPage.day(through, calendar: calendar, locale: locale, weekday: true)) \(through.formatted(year))"
        // A 0 isn't a fact worth posting: no code names, no line for them.
        let facts =
            (wordsPerMinute == nil ? [] : [Fact(number: number(weekWords), text: week)])
            + (codeNames == 0 ? [] : [codes])
        return Printout(
            range: range,
            hero: number(wordsPerMinute ?? weekWords),
            heroLabel: wordsPerMinute == nil ? "\(words(weekWords)) this week" : "words a minute",
            measured: wordsPerMinute == nil ? nil : "measured from my own speech",
            facts: facts,
            since: "Since \(InsightsPage.day(since, calendar: calendar, locale: locale, weekday: false))",
            total: "\(number(totalWords)) \(words(totalWords))",
            talked: "on \(number(talkedDays)) \(talkedDays == 1 ? "day" : "days")")
    }
}
