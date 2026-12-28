import Foundation

/// A view of the existing history rows. No separate history or index.
public struct HistorySearch: Sendable {
    public enum Scope: Sendable {
        case dictations, questions

        public func includes(_ entry: RecentDictations.Entry) -> Bool {
            switch self {
            case .dictations: entry.answer == nil
            case .questions: entry.answer != nil
            }
        }
    }

    public struct App: Identifiable, Equatable, Sendable {
        public let id: String
        public let name: String
    }

    /// Only dictations with a known app offer an exact filter. Others still match by text.
    public static func apps(in recent: RecentDictations) -> [App] {
        var seen = Set<String>()
        return recent.entries.compactMap { entry in
            guard Scope.dictations.includes(entry), let id = entry.bundleID,
                id.contains(where: { !$0.isWhitespace }), entry.app.contains(where: { !$0.isWhitespace }),
                seen.insert(id).inserted
            else { return nil }
            return App(id: id, name: entry.app)
        }
    }

    public struct Day: Identifiable, Sendable {
        public let id: Date
        public let entries: [RecentDictations.Entry]
    }

    public let days: [Day]

    public init(
        _ recent: RecentDictations, query: String, scope: Scope? = nil, bundleID: String? = nil,
        calendar: Calendar = .current
    ) {
        let terms = query.split(whereSeparator: \.isWhitespace).map(String.init)
        let matches = recent.entries.filter { entry in
            if let scope, !scope.includes(entry) { return false }
            guard bundleID == nil || entry.bundleID == bundleID else { return false }
            return terms.allSatisfy {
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

extension RecentDictations.Entry {
    public var hasCopyableAnswer: Bool {
        answer?.contains(where: { !$0.isWhitespace }) == true
    }

    public var historyCopyText: String {
        if let answer, hasCopyableAnswer { return answer }
        return text
    }
}
