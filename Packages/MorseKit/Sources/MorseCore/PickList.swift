import Foundation

/// What a paper sheet picker shows and where the keyboard is in it: its choices in a fixed
/// order, then the actions below them; a search over the choices once there are more than
/// seven; and the one highlighted row that the pointer or the arrow keys move.
public struct PickList: Sendable, Equatable {
    public enum Row: Sendable, Equatable, Identifiable {
        case choice(id: String, name: String)
        case action(id: String, name: String)

        public var id: String {
            switch self {
            case .choice(let id, _), .action(let id, _): id
            }
        }

        public var name: String {
            switch self {
            case .choice(_, let name), .action(_, let name): name
            }
        }

        public var isAction: Bool {
            if case .action = self { return true }
            return false
        }
    }

    /// What Return would do.
    public enum Pick: Sendable, Equatable {
        case choice(String)
        case action(String)
    }

    /// More choices than this and the sheet offers a search field.
    public static let searchAbove = 7

    public let rows: [Row]
    public let current: String?
    public private(set) var highlighted: String?

    /// What's typed in the search field. Setting it highlights the first match; clearing it
    /// goes back to the current choice.
    public var query = "" {
        didSet {
            let shown = visible
            highlighted = (query.isEmpty ? shown.first { $0.id == current } : nil)?.id ?? shown.first?.id
        }
    }

    public init(rows: [Row], current: String?) {
        self.rows = rows
        self.current = current
        highlighted = rows.first { $0.id == current }?.id ?? rows.first?.id
    }

    public var showsSearch: Bool { rows.filter { !$0.isAction }.count > Self.searchAbove }

    /// The rows on screen: all of them, or the choices that match the search.
    public var visible: [Row] {
        let words = Self.words(query)
        guard !words.isEmpty else { return rows }
        return rows.filter { !$0.isAction && Self.matches(Self.words($0.name), words) }
    }

    public var picked: Pick? {
        guard let highlighted, let row = visible.first(where: { $0.id == highlighted }) else { return nil }
        return row.isAction ? .action(row.id) : .choice(row.id)
    }

    /// The arrow keys: up is negative. Stops at the first and last rows.
    public mutating func move(by step: Int) {
        let shown = visible
        guard !shown.isEmpty else { return }
        let at = shown.firstIndex { $0.id == highlighted } ?? (step > 0 ? -1 : shown.count)
        highlighted = shown[min(max(at + step, 0), shown.count - 1)].id
    }

    /// The pointer moved onto a row.
    public mutating func highlight(_ id: String) {
        if visible.contains(where: { $0.id == id }) { highlighted = id }
    }

    /// Type to select, when there's no search field: the first choice starting with `prefix`.
    /// Nothing matching leaves the highlight where it was, as in a Mac menu.
    public mutating func jump(to prefix: String) {
        let typed = Self.fold(prefix)
        guard !typed.isEmpty else { return }
        if let row = rows.first(where: { !$0.isAction && Self.fold($0.name).hasPrefix(typed) }) {
            highlighted = row.id
        }
    }

    /// Each typed word starts a word of the name, in order: "cl" finds Claude, "code" finds
    /// "T3 Code (Beta)", "café no" finds "Café Notes".
    private static func matches(_ name: [String], _ typed: [String]) -> Bool {
        var start = 0
        for word in typed {
            guard let index = name[start...].firstIndex(where: { $0.hasPrefix(word) }) else { return false }
            start = index + 1
        }
        return true
    }

    private static func words(_ text: String) -> [String] {
        fold(text).split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }

    private static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }
}
