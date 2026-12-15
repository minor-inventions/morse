import Foundation

/// Numbers are references into one visible page of one observation. A number
/// cannot be reused after paging, changing the request, or closing the bar.
public struct ControlChoices: Identifiable, Equatable, Sendable {
    public let id = UUID()
    public static let count = 6
    public let page: Int
    public var hasNext: Bool { (page + 1) * Self.count < all.count }
    public var hasPrevious: Bool { page > 0 }
    public var visible: [ControlTarget] {
        Array(all.dropFirst(page * Self.count).prefix(Self.count))
    }
    public var description: String {
        if command == .browse { return "Choose a control" }
        return "Which “\(all.first?.name ?? "control")”?"
    }

    let command: ControlCommand
    let all: [ControlTarget]

    init?(_ command: ControlCommand, scene: ControlScene) {
        let query: String?
        switch command {
        case .press(let q), .focus(let q), .set(let q, _), .show(let q), .showSetting(let q, _): query = q
        case .browse: query = nil
        default: return nil
        }
        let targets = scene.targets.filter { item in
            guard item.enabled else { return false }
            return query.map { item.matches($0) } ?? true
        }
        guard !targets.isEmpty else { return nil }
        all = targets.sorted {
            if $0.frame.minY != $1.frame.minY { return $0.frame.minY < $1.frame.minY }
            if $0.frame.minX != $1.frame.minX { return $0.frame.minX < $1.frame.minX }
            return $0.id < $1.id
        }
        self.command = command
        page = 0
    }

    private init(_ previous: Self, page: Int) {
        self.command = previous.command
        self.all = previous.all
        self.page = page
    }

    func turn(forward: Bool) -> Self? {
        guard forward ? hasNext : hasPrevious else { return nil }
        return Self(self, page: page + (forward ? 1 : -1))
    }

    static func number(_ request: String) -> Int? {
        var text = request
        for prefix in ["click ", "choose ", "press ", "pick ", "select ", "number "] where text.hasPrefix(prefix) {
            text.removeFirst(prefix.count)
        }
        let names = ["one", "two", "three", "four", "five", "six"]
        return names.firstIndex(of: text).map { $0 + 1 } ?? Int(text)
    }
}
