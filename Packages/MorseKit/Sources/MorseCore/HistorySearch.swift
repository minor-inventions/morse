import Foundation

/// A view of the rows Home can already show. No separate history or index.
public struct HistorySearch: Sendable {
    public struct Day: Identifiable, Sendable {
        public let id: Date
        public let entries: [RecentDictations.Entry]
    }

    public let days: [Day]

    public init(_ recent: RecentDictations, query: String, calendar: Calendar = .current) {
        let terms = query.split(whereSeparator: \.isWhitespace).map(String.init)
        let matches = recent.entries.filter { entry in
            terms.allSatisfy {
                entry.text.localizedCaseInsensitiveContains($0) || entry.app.localizedCaseInsensitiveContains($0)
            }
        }
        let grouped = Dictionary(grouping: matches) { calendar.startOfDay(for: $0.date) }
        days = grouped.map { Day(id: $0.key, entries: $0.value) }.sorted { $0.id > $1.id }
    }

    public func entry(for selected: RecentDictations.Entry.ID?) -> RecentDictations.Entry? {
        days.lazy.flatMap(\.entries).first { $0.id == selected }
    }

    public enum Direction: Sendable { case up, down }

    public func move(_ direction: Direction, from selected: RecentDictations.Entry.ID?) -> RecentDictations.Entry? {
        let entries = days.flatMap(\.entries)
        guard let index = entries.firstIndex(where: { $0.id == selected }) else { return entries.first }
        let next = index + (direction == .down ? 1 : -1)
        return entries.indices.contains(next) ? entries[next] : entries[index]
    }
}
