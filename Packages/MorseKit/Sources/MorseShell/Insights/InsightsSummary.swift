import Foundation

/// Home's numbers, from the daily counts: how fast you talk, this week against the one
/// before, code names spelled right, and every day since the first as Morse tape. A week is
/// today and the 6 days before it.
public struct InsightsSummary: Equatable, Sendable {
    /// Words this week.
    public let thisWeek: Int
    /// Words today.
    public let today: Int
    /// Words in the 7 days before this week.
    public let lastWeek: Int
    /// From this week's recordings; nil under `timedAtLeast` of them.
    public let wordsPerMinute: Int?
    /// Changes the code-words stage made this week.
    public let codeNames: Int
    /// The first day counted is today.
    public let startedToday: Bool
    /// Every day since counting began.
    public let tape: Tape
    /// The first day with words: where the tape starts.
    public let since: Date
    /// Every word since then, and the days they were said on.
    public let totalWords: Int
    public let talkedDays: Int

    /// This week's recording time, toward `timedAtLeast`.
    public let timedSeconds: Double

    /// The least recording time the speed is worked out from: less says little.
    public static let timedAtLeast: Double = 120

    /// Before there's a speed: when it shows, then " · 38 s so far" once anything is timed.
    /// Two lines at most in Home's column.
    public var untilSpeed: String? {
        guard wordsPerMinute == nil else { return nil }
        return [Self.speedShows, Self.progress(timedSeconds)].compactMap { $0 }.joined(separator: " · ")
    }

    /// The line Home and the page print where the speed will be.
    public static let speedShows = "Speed shows after 2 min of talking"

    /// "38 s so far", or nil with nothing timed.
    public static func progress(_ seconds: Double) -> String? {
        // Count completed seconds so 119.5 never reads as the two-minute threshold.
        seconds < 1 ? nil : "\(length(seconds.rounded(.down))) so far"
    }

    /// "38 s", "2 min", "62 min 22 s".
    public static func length(_ seconds: Double) -> String {
        let whole = Int(seconds.rounded())
        if whole < 60 { return "\(whole) s" }
        return whole % 60 == 0 ? "\(whole / 60) min" : "\(whole / 60) min \(whole % 60) s"
    }

    /// Nil when nothing was dictated in the last 7 days.
    public init?(_ totals: DailyTotals, now: Date = .now, calendar: Calendar = .current) {
        let today = calendar.startOfDay(for: now)
        func back(_ days: Int) -> Date { calendar.date(byAdding: .day, value: -days, to: today) ?? today }
        let week = totals.days(from: back(6), through: today, calendar: calendar)
        guard !week.isEmpty else { return nil }
        thisWeek = week.reduce(0) { $0 + $1.words }
        self.today = week.last { $0.date == DailyTotals.key(today, calendar: calendar) }?.words ?? 0
        let seconds = week.reduce(0) { $0 + $1.seconds }
        timedSeconds = seconds
        let timedWords = week.reduce(0) { $0 + $1.timedWords }
        wordsPerMinute = seconds < Self.timedAtLeast ? nil : Int((Double(timedWords) / seconds * 60).rounded())
        codeNames = week.reduce(0) { $0 + $1.codeNames }
        startedToday = totals.days.first?.date == DailyTotals.key(today, calendar: calendar)
        lastWeek = totals.days(from: back(13), through: back(7), calendar: calendar).reduce(0) { $0 + $1.words }
        tape = Tape(totals, today: today, calendar: calendar)
        since = totals.firstTalked.flatMap { DailyTotals.date($0.date, calendar: calendar) } ?? today
        totalWords = totals.days.reduce(0) { $0 + $1.words }
        talkedDays = totals.days.count { $0.words > 0 }
    }

    /// Under this week's words: "words this week, up 18%".
    public var weekLabel: String {
        if startedToday { return thisWeek == 1 ? "word today" : "words today" }
        let noun = thisWeek == 1 ? "word this week" : "words this week"
        guard lastWeek > 0 else { return noun }
        let comparison = Self.weekChange(thisWeek, from: lastWeek) ?? "the same as the week before"
        return "\(noun), \(comparison)"
    }

    /// The caller handles a missing baseline. Only equal counts are unchanged.
    static func weekChange(_ words: Int, from previous: Int) -> String? {
        guard previous > 0, words != previous else { return nil }
        let direction = words > previous ? "up" : "down"
        let percent = Int((Double(abs(words - previous)) / Double(previous) * 100).rounded())
        return percent == 0 ? "\(direction) less than 1%" : "\(direction) \(percent)%"
    }

    /// The menu bar's line beside this week's tape: "152 words a minute", or under 2 minutes
    /// of talking, "212 words today" (this week's words when there are none today).
    public func glance(locale: Locale = .current) -> String {
        if let wordsPerMinute { return "\(wordsPerMinute.formatted(.number.locale(locale))) words a minute" }
        let (count, when) = today > 0 ? (today, "today") : (thisWeek, "this week")
        return "\(count.formatted(.number.locale(locale))) \(count == 1 ? "word" : "words") \(when)"
    }
}
