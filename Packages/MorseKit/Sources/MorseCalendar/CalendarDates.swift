import Foundation

/// Reads the days and times people (and the planner) say: "tomorrow", "Thursday at 3",
/// "2026-12-24T15:00", "this week". Always in `calendar`'s time zone, from `now`.
/// Strict: what it can't read is nil, never a guess at another day.
public struct CalendarDates: Sendable {
    public var calendar: Calendar
    public var now: Date

    public init(now: Date = Date(), calendar: Calendar = .autoupdatingCurrent) {
        self.now = now
        self.calendar = calendar
    }

    /// How long an event lasts.
    public enum Length: Sendable, Equatable {
        case minutes(Int)
        case allDay
    }

    /// A start the planner or the user named: `timed` false for a day alone (an all-day event).
    public struct Start: Sendable, Equatable {
        public var date: Date
        public var timed: Bool
    }

    // MARK: Ranges

    /// "tomorrow", "thursday", "2026-12-24", "2026-12-24 2026-12-26", "thursday to saturday",
    /// "this week", "next week", "this weekend": from the start of the first day to the end of the last.
    public func range(_ text: String) -> DateInterval? {
        var words = Words(text)
        guard let found = range(&words), words.isEmpty else { return nil }
        return found
    }

    /// The day or range named in a sentence: "what's on tomorrow?". Nil when other words could
    /// change which day is meant ("a week from Thursday", "Thursday or Friday"): never a guess.
    public func range(in sentence: String) -> DateInterval? {
        let all = Words(sentence)
        for index in all.tokens.indices {
            var words = all
            words.tokens.removeFirst(index)
            guard let found = range(&words) else { continue }
            let rest = all.tokens.prefix(index) + words.tokens
            return rest.contains(where: movesDay) ? nil : found
        }
        return nil
    }

    /// Whether a sentence names any day at all, even one `range(in:)` won't settle on.
    public func namesDay(in sentence: String) -> Bool {
        let all = Words(sentence)
        return all.tokens.indices.contains { index in
            var words = all
            words.tokens.removeFirst(index)
            return range(&words) != nil
        }
    }

    /// Words that, left over beside a day, could make it another day.
    private static let movers: Set<String> = [
        "after", "before", "since", "until", "till", "by", "next", "last", "past", "previous", "following", "every",
        "each", "except", "but", "days", "week", "weeks", "weekend", "weekends", "month", "months", "year", "years",
        "today", "tonight", "tomorrow", "yesterday",
    ]

    private func movesDay(_ word: String) -> Bool {
        Self.movers.contains(word) || Self.weekdays[word] != nil || Self.months[word] != nil
            || Self.isoDay(word) != nil
    }

    private func range(_ words: inout Words) -> DateInterval? {
        words.skip("on", "for", "from", "the")
        if let week = week(&words) { return week }
        guard let first = day(&words) else { return nil }
        var last = first
        var lookahead = words
        if lookahead.take("to", "until", "through", "thru", "-", "and") || lookahead.peekDay(self) {
            if let end = day(&lookahead), end >= first {
                last = end
                words = lookahead
            }
        }
        guard let end = calendar.date(byAdding: .day, value: 1, to: last) else { return nil }
        return DateInterval(start: first, end: end)
    }

    private func week(_ words: inout Words) -> DateInterval? {
        var lookahead = words
        let next = lookahead.take("next")
        if !next { _ = lookahead.take("this") }
        let today = calendar.startOfDay(for: now)
        if lookahead.take("week") {
            guard let thisWeek = calendar.dateInterval(of: .weekOfYear, for: now) else { return nil }
            words = lookahead
            if next {
                guard let end = calendar.date(byAdding: .day, value: 7, to: thisWeek.end) else { return nil }
                return DateInterval(start: thisWeek.end, end: end)
            }
            return DateInterval(start: today, end: thisWeek.end)
        }
        if lookahead.take("weekend") {
            words = lookahead
            var saturday = weekday(7, onOrAfter: today)
            if next { saturday = calendar.date(byAdding: .day, value: 7, to: saturday) ?? saturday }
            // On a Sunday, "this weekend" is today.
            if !next, calendar.component(.weekday, from: today) == 1 {
                return DateInterval(start: today, end: calendar.date(byAdding: .day, value: 1, to: today) ?? today)
            }
            guard let end = calendar.date(byAdding: .day, value: 2, to: saturday) else { return nil }
            return DateInterval(start: saturday, end: end)
        }
        return nil
    }

    // MARK: Days

    /// The start of the day `text` names.
    public func day(_ text: String) -> Date? {
        var words = Words(text)
        guard let found = day(&words), words.isEmpty else { return nil }
        return found
    }

    fileprivate func day(_ words: inout Words) -> Date? {
        let today = calendar.startOfDay(for: now)
        words.skip("on")
        guard let word = words.first else { return nil }
        if let iso = Self.isoDay(word), let date = exactDate(iso) {
            words.drop()
            return date
        }
        switch word {
        case "today", "tonight":
            words.drop()
            return today
        case "tomorrow":
            words.drop()
            return calendar.date(byAdding: .day, value: 1, to: today)
        case "yesterday":
            words.drop()
            return calendar.date(byAdding: .day, value: -1, to: today)
        default: break
        }
        var relative = words
        if relative.take("day") {
            let after = relative.take("after")
            if after ? relative.take("tomorrow") : relative.take("before") && relative.take("yesterday") {
                words = relative
                return calendar.date(byAdding: .day, value: after ? 2 : -2, to: today)
            }
        }
        var lookahead = words
        let next = lookahead.take("next")
        if !next { _ = lookahead.take("this") }
        if let name = lookahead.first, let weekday = Self.weekdays[name] {
            lookahead.drop()
            words = lookahead
            let found = self.weekday(weekday, onOrAfter: today)
            // "Next Thursday" on a Thursday is a week away; any other day it's the coming one.
            if next, found == today { return calendar.date(byAdding: .day, value: 7, to: found) }
            return found
        }
        return monthDay(&words)
    }

    /// "december 24", "dec 24th", "24 december", with an optional year; a day already past
    /// this year is next year's.
    private func monthDay(_ words: inout Words) -> Date? {
        var lookahead = words
        var month: Int?
        var day: Int?
        if let name = lookahead.first, let named = Self.months[name] {
            lookahead.drop()
            month = named
            day = lookahead.first.flatMap(Self.ordinal)
            if day != nil { lookahead.drop() }
        } else if let number = lookahead.first.flatMap(Self.ordinal) {
            lookahead.drop()
            _ = lookahead.take("of")
            if let name = lookahead.first, let named = Self.months[name] {
                lookahead.drop()
                month = named
                day = number
            }
        }
        guard let month, let day else { return nil }
        var year = calendar.component(.year, from: now)
        if let written = lookahead.first, written.count == 4, let value = Int(written), (2000...2100).contains(value) {
            lookahead.drop()
            year = value
        } else if let date = calendar.date(from: DateComponents(year: year, month: month, day: day)),
            date < calendar.startOfDay(for: now)
        {
            year += 1
        }
        guard let date = calendar.date(from: DateComponents(year: year, month: month, day: day)),
            calendar.component(.day, from: date) == day
        else { return nil }
        words = lookahead
        return date
    }

    private func weekday(_ weekday: Int, onOrAfter day: Date) -> Date {
        let current = calendar.component(.weekday, from: day)
        let ahead = (weekday - current + 7) % 7
        return calendar.date(byAdding: .day, value: ahead, to: day) ?? day
    }

    /// Foundation rolls an impossible day or a skipped clock time forward by default.
    private func exactDate(_ parts: DateComponents) -> Date? {
        guard parts.isValidDate(in: calendar) else { return nil }
        return calendar.date(from: parts)
    }

    // MARK: Starts

    /// "thursday at 3", "tomorrow 9:30am", "2026-12-24T15:00", "2026-12-24 15:00", "at noon",
    /// or a day alone. A time with no day is today's, or tomorrow's once it has passed.
    public func start(_ text: String) -> Start? {
        var words = Words(text)
        if let first = words.first, let stamp = Self.isoStamp(first) {
            words.drop()
            guard words.isEmpty, let date = exactDate(stamp) else { return nil }
            return Start(date: date, timed: true)
        }
        var found: Date?
        var time: (hour: Int, minute: Int)?
        while !words.isEmpty {
            if found == nil, let day = day(&words) {
                found = day
                continue
            }
            if time == nil, let clock = clock(&words, alone: found != nil && words.tokens.count == 1) {
                time = clock
                continue
            }
            return nil
        }
        guard let time else { return found.map { Start(date: $0, timed: false) } }
        let base = found ?? calendar.startOfDay(for: now)
        guard var date = calendar.date(bySettingHour: time.hour, minute: time.minute, second: 0, of: base) else {
            return nil
        }
        if found == nil, date <= now, let tomorrow = calendar.date(byAdding: .day, value: 1, to: date) {
            date = tomorrow
        }
        guard calendar.component(.hour, from: date) == time.hour, calendar.component(.minute, from: date) == time.minute
        else { return nil }
        return Start(date: date, timed: true)
    }

    /// "at 3", "3pm", "3 pm", "3:30", "15:00", "noon", "midnight". An hour with no am or pm is
    /// read as people mean it in a working day: 1 to 6 is afternoon, 7 to 11 morning, 12 noon.
    /// `alone`: a bare number counts only as the last word after a day ("thursday 3").
    private func clock(_ words: inout Words, alone: Bool) -> (hour: Int, minute: Int)? {
        var lookahead = words
        let at = lookahead.take("at")
        guard let word = lookahead.first else { return nil }
        if word == "noon" || word == "midday" {
            lookahead.drop()
            words = lookahead
            return (12, 0)
        }
        if word == "midnight" {
            lookahead.drop()
            words = lookahead
            return (0, 0)
        }
        guard let match = word.wholeMatch(of: /(\d{1,2})(?::(\d{2}))?(am|pm)?/) else { return nil }
        lookahead.drop()
        var meridiem = match.3.map(String.init)
        if meridiem == nil, let next = lookahead.first, next == "am" || next == "pm" {
            meridiem = next
            lookahead.drop()
        }
        guard var hour = Int(match.1), let minute = Int(match.2 ?? "0"), minute < 60 else { return nil }
        let marked = meridiem != nil || match.2 != nil
        guard at || marked || alone else { return nil }
        switch meridiem {
        case "am"?:
            guard (1...12).contains(hour) else { return nil }
            if hour == 12 { hour = 0 }
        case "pm"?:
            guard (1...12).contains(hour) else { return nil }
            if hour != 12 { hour += 12 }
        default:
            guard hour < 24 else { return nil }
            if (1...6).contains(hour) { hour += 12 }
        }
        words = lookahead
        return (hour, minute)
    }

    // MARK: Lengths

    /// "30m", "45min", "1h", "1h30m", "1h30", "90 minutes", "1.5h", "2 hours", "allday".
    public static func length(_ text: String) -> Length? {
        let written = text.lowercased().replacingOccurrences(of: " ", with: "")
        if ["allday", "all-day", "wholeday"].contains(written) { return .allDay }
        if let match = written.wholeMatch(of: /(\d{1,2})(?:h|hr|hrs|hour|hours)(?:(\d{1,2})(?:m|min|mins|minutes?)?)?/),
            let hours = Int(match.1)
        {
            let minutes = match.2.flatMap { Int($0) } ?? 0
            guard minutes < 60 else { return nil }
            return duration(hours * 60 + minutes)
        }
        if let match = written.wholeMatch(of: /(\d{1,2})\.(\d)(?:h|hr|hrs|hour|hours)/), let hours = Int(match.1),
            let tenths = Int(match.2)
        {
            return duration(hours * 60 + tenths * 6)
        }
        if let match = written.wholeMatch(of: /(\d{1,4})(?:m|min|mins|minute|minutes)/), let minutes = Int(match.1) {
            return duration(minutes)
        }
        return nil
    }

    private static func duration(_ minutes: Int) -> Length? {
        (1...(24 * 60)).contains(minutes) ? .minutes(minutes) : nil
    }

    // MARK: Words

    static let weekdays: [String: Int] = [
        "sunday": 1, "sun": 1, "monday": 2, "mon": 2, "tuesday": 3, "tue": 3, "tues": 3, "wednesday": 4, "wed": 4,
        "thursday": 5, "thu": 5, "thur": 5, "thurs": 5, "friday": 6, "fri": 6, "saturday": 7, "sat": 7,
    ]

    static let months: [String: Int] = [
        "january": 1, "jan": 1, "february": 2, "feb": 2, "march": 3, "mar": 3, "april": 4, "apr": 4, "may": 5,
        "june": 6, "jun": 6, "july": 7, "jul": 7, "august": 8, "aug": 8, "september": 9, "sep": 9, "sept": 9,
        "october": 10, "oct": 10, "november": 11, "nov": 11, "december": 12, "dec": 12,
    ]

    /// "24", "24th", "1st".
    static func ordinal(_ word: String) -> Int? {
        guard let match = word.wholeMatch(of: /(\d{1,2})(?:st|nd|rd|th)?/), let day = Int(match.1),
            (1...31).contains(day)
        else { return nil }
        return day
    }

    static func isoDay(_ word: String) -> DateComponents? {
        guard let match = word.wholeMatch(of: /(\d{4})-(\d{2})-(\d{2})/), let year = Int(match.1),
            let month = Int(match.2), let day = Int(match.3), (1...12).contains(month), (1...31).contains(day)
        else { return nil }
        return DateComponents(year: year, month: month, day: day)
    }

    static func isoStamp(_ word: String) -> DateComponents? {
        guard let match = word.wholeMatch(of: /(\d{4}-\d{2}-\d{2})t(\d{2}):(\d{2})/),
            var parts = isoDay(String(match.1)),
            let hour = Int(match.2), let minute = Int(match.3), hour < 24, minute < 60
        else { return nil }
        parts.hour = hour
        parts.minute = minute
        return parts
    }
}

/// A phrase's words, lowercased, without the punctuation speech leaves around them.
fileprivate struct Words {
    var tokens: [String]

    init(_ text: String) {
        var cleaned = text.lowercased()
        for (spelled, plain) in [("a.m.", "am"), ("p.m.", "pm"), ("’", "'")] {
            cleaned = cleaned.replacingOccurrences(of: spelled, with: plain)
        }
        // "2026-12-24 15:00" is one stamp.
        cleaned = cleaned.replacing(/(\d{4}-\d{2}-\d{2}) (\d{1,2}:\d{2})/) { "\($0.1)t\($0.2)" }
        let separators = CharacterSet(charactersIn: ",.?!;\"()").union(.whitespacesAndNewlines)
        tokens = cleaned.components(separatedBy: separators).filter { !$0.isEmpty }
    }

    var isEmpty: Bool { tokens.isEmpty }
    var first: String? { tokens.first }
    mutating func drop() { tokens.removeFirst() }

    /// Takes the next word when it's one of `options`.
    mutating func take(_ options: String...) -> Bool {
        guard let first, options.contains(first) else { return false }
        tokens.removeFirst()
        return true
    }

    mutating func skip(_ options: String...) {
        while let first, options.contains(first) { tokens.removeFirst() }
    }

    func peekDay(_ dates: CalendarDates) -> Bool {
        var copy = self
        return dates.day(&copy) != nil
    }
}
