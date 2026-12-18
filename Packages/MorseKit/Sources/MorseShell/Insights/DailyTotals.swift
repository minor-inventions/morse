import Foundation
import MorseSpeech

/// How much was dictated each day, kept past history's 7 days for Home's numbers: dates and
/// counts only, never what was said (ADR 0089). Lives in `TotalsFile`, kept and cleared with
/// history. Questions to the assistant don't count.
public struct DailyTotals: Codable, Equatable, Sendable {
    /// One day where the user is.
    public struct Day: Codable, Equatable, Sendable {
        /// "2027-01-15": the day in the user's calendar when it was written.
        public let date: String
        public var words = 0
        public var dictations = 0
        /// Recording time with the quiet trimmed off both ends.
        public var seconds: Double = 0
        /// The words of the dictations `seconds` measured. Days filled from history have
        /// words but no recording time, and mustn't count toward the speed.
        public var timedWords = 0
        /// Changes the code-words stage made (`CodeWords`, sources `code-…`).
        public var codeNames = 0
        /// Dictations per app, by bundle ID.
        public var apps: [String: Int] = [:]

        init(date: String) {
            self.date = date
        }

        /// A count an older build didn't write reads as 0, so a file from another build still
        /// loads: one that didn't would be replaced by history's week, losing every day before it.
        public init(from decoder: any Decoder) throws {
            let saved = try decoder.container(keyedBy: CodingKeys.self)
            date = try saved.decode(String.self, forKey: .date)
            words = try saved.decodeIfPresent(Int.self, forKey: .words) ?? 0
            dictations = try saved.decodeIfPresent(Int.self, forKey: .dictations) ?? 0
            seconds = try saved.decodeIfPresent(Double.self, forKey: .seconds) ?? 0
            timedWords = try saved.decodeIfPresent(Int.self, forKey: .timedWords) ?? 0
            codeNames = try saved.decodeIfPresent(Int.self, forKey: .codeNames) ?? 0
            apps = try saved.decodeIfPresent([String: Int].self, forKey: .apps) ?? [:]
        }
    }

    /// One dictation as it's counted: its text only for the number of words, never kept.
    public struct Dictation: Sendable {
        let words: Int
        let seconds: Double
        let codeNames: Int
        let bundleID: String?
        let counted: Bool

        /// `seconds`: recording time with the quiet trimmed off both ends, 0 when unknown.
        /// `changes`: what the text stages wrote. Nothing is counted for what went to a
        /// password field or was said under secure input, as history doesn't list it.
        public init(
            text: String, seconds: Double, changes: [Change], bundleID: String?, secureInput: Bool,
            passwordField: Bool
        ) {
            words = text.split(whereSeparator: \.isWhitespace).count
            self.seconds = seconds
            codeNames = changes.count { $0.source.hasPrefix(Self.codeWordsPrefix) }
            self.bundleID = bundleID.flatMap { $0.isEmpty ? nil : $0 }
            counted = HistoryRule.mayList(secureInput: secureInput, passwordField: passwordField)
        }

        /// What the code-words stage's sources start with (`CodeWords.standard`, near misses).
        static let codeWordsPrefix = "code-"
    }

    /// Oldest first, only days with a dictation.
    public private(set) var days: [Day] = []

    public init() {}

    /// The dictations in history, the first time there are no counts: their words, apps
    /// and days, without recording time or code names, which history doesn't hold.
    public init(backfilling entries: some Sequence<RecentDictations.Entry>, calendar: Calendar = .current) {
        for entry in entries where HistorySearch.Scope.dictations.includes(entry) {
            let dictation = Dictation(
                text: entry.text, seconds: 0, changes: [], bundleID: entry.bundleID, secureInput: false,
                passwordField: false)
            add(dictation, at: entry.date, calendar: calendar)
        }
    }

    /// On disk: just the days.
    public init(from decoder: any Decoder) throws {
        days = try decoder.singleValueContainer().decode([Day].self).sorted { $0.date < $1.date }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(days)
    }

    public mutating func add(_ dictation: Dictation, at date: Date = .now, calendar: Calendar = .current) {
        guard dictation.counted else { return }
        let key = Self.key(date, calendar: calendar)
        // Usually today, the last day.
        var day = days.lastIndex { $0.date <= key } ?? -1
        if day < 0 || days[day].date != key {
            day += 1
            days.insert(Day(date: key), at: day)
        }
        days[day].words += dictation.words
        days[day].dictations += 1
        if dictation.seconds > 0 {
            days[day].seconds += dictation.seconds
            days[day].timedWords += dictation.words
        }
        days[day].codeNames += dictation.codeNames
        if let app = dictation.bundleID { days[day].apps[app, default: 0] += 1 }
    }

    /// The days from `start` to `end`, both included.
    func days(from start: Date, through end: Date, calendar: Calendar) -> [Day] {
        let first = Self.key(start, calendar: calendar)
        let last = Self.key(end, calendar: calendar)
        return days.filter { $0.date >= first && $0.date <= last }
    }

    /// The first day with words.
    var firstTalked: Day? { days.first { $0.words > 0 } }

    /// "2027-01-15" back into the start of that day.
    static func date(_ key: String, calendar: Calendar) -> Date? {
        let numbers = key.split(separator: "-").compactMap { Int($0) }
        guard numbers.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: numbers[0], month: numbers[1], day: numbers[2]))
    }

    static func key(_ date: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
}
