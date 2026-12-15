import Foundation

/// Home's last 7 days, counted from the local history Morse already keeps
/// (docs/adr/0013-local-history.md): nothing new is stored. Dictations only; questions
/// to the assistant don't count.
public struct WeekSummary: Equatable, Sendable {
    public struct App: Equatable, Sendable {
        public let name: String
        public let count: Int
    }

    /// Words said, split on whitespace like the history preview.
    public let words: Int
    public let dictations: Int
    /// Dictations since midnight where the user is.
    public let today: Int
    /// The apps talked into most, most first; ties go to the one used last.
    public let apps: [App]

    /// How many apps Home lists.
    public static let shownApps = 4

    /// Nil when nothing was dictated in the last 7 days: Home then shows no numbers.
    public init?(
        _ entries: some Sequence<RecentDictations.Entry>, now: Date = .now, calendar: Calendar = .current
    ) {
        let since = now.addingTimeInterval(-RecentDictations.maxAge)
        let week = entries.filter { HistorySearch.Scope.dictations.includes($0) && $0.date > since && $0.date <= now }
        guard !week.isEmpty else { return nil }
        words = week.reduce(0) { $0 + $1.text.split(whereSeparator: \.isWhitespace).count }
        dictations = week.count
        today = week.count { calendar.isDate($0.date, inSameDayAs: now) }

        var byApp: [String: (name: String, count: Int, last: Date)] = [:]
        for entry in week where !entry.app.isEmpty {
            let key = entry.bundleID.flatMap { $0.isEmpty ? nil : $0 } ?? entry.app
            var app = byApp[key] ?? (entry.app, 0, entry.date)
            app.count += 1
            if entry.date >= app.last { (app.name, app.last) = (entry.app, entry.date) }
            byApp[key] = app
        }
        apps = byApp.values
            .sorted { $0.count != $1.count ? $0.count > $1.count : $0.last > $1.last }
            .prefix(Self.shownApps)
            .map { App(name: $0.name, count: $0.count) }
    }
}
