import Foundation

/// The coding-agent sessions waiting for you, newest "needs you" first, then newest "done".
///
/// Memory only: never saved, and never logged beyond counts (`summary`). Morse quitting
/// forgets it. A pure value: the app feeds it signals and the time, and asks `nextExpiry`
/// when to look again, so nothing polls.
public struct Waiting: Equatable, Sendable {
    /// One session: its tool, plus the tool's session id or, without one, its folder.
    public struct Key: Hashable, Sendable {
        public let tool: String
        public let session: String

        public init(_ signal: AgentSignal) {
            tool = signal.tool
            session = signal.session.map { "id:\($0)" } ?? "folder:\(signal.destination.folder ?? "")"
        }
    }

    public struct Item: Equatable, Sendable, Identifiable {
        public let key: Key
        public let state: AgentSignal.State
        public let destination: AgentSignal.Destination
        /// When this state arrived. A repeat inside `debounce` keeps the first time.
        public let since: Date
        public var id: Key { key }
        public var tool: String { key.tool }
        /// The working folder's last part, for the hover list.
        public var folderName: String? { destination.folder.map { ($0 as NSString).lastPathComponent } }
    }

    /// A state worth one glance: a session new to the list, or one whose state changed.
    public struct Arrival: Equatable, Sendable {
        public let item: Item
    }

    /// Repeats of the same state from the same session this close together are one event.
    /// Codex inside T3 Code sends its notice twice about 4 s apart.
    public static let debounce: TimeInterval = 10
    /// A finished session you didn't come back to in 30 minutes has been seen or forgotten.
    public static let doneLifetime: TimeInterval = 30 * 60
    /// A blocked agent waits as long as it takes, but a session closed without saying so
    /// (a terminal window shut mid-prompt) mustn't stay orange forever: four hours.
    public static let needsYouLifetime: TimeInterval = 4 * 60 * 60
    /// At most this many sessions, so a flood of messages stays small; the oldest go first.
    public static let capacity = 16

    public private(set) var items: [Item] = []
    private var arrival: Arrival?

    public init() {}

    public var isEmpty: Bool { items.isEmpty }
    /// What a click opens: the newest session that needs you, else the newest that's done.
    public var top: Item? { items.first }
    public var needsYouCount: Int { items.count { $0.state == .needsYou } }
    /// Counts only, for logs: never tools' sessions or folders.
    public var summary: String { "\(items.count) waiting, \(needsYouCount) need you" }

    /// Applies one signal. Returns whether the list changed.
    @discardableResult
    public mutating func receive(_ signal: AgentSignal, at now: Date) -> Bool {
        let key = Key(signal)
        let old = items.firstIndex { $0.key == key }
        guard signal.state == .done || signal.state == .needsYou else {
            guard let old, signal.state == .clear || items[old].state == .needsYou else { return false }
            items.remove(at: old)
            if arrival?.item.key == key { arrival = nil }
            return true
        }
        if let old, items[old].state == signal.state, now.timeIntervalSince(items[old].since) < Self.debounce {
            return false
        }
        if let old { items.remove(at: old) }
        let item = Item(key: key, state: signal.state, destination: signal.destination, since: now)
        items.append(item)
        sort()
        while items.count > Self.capacity {
            let oldest = items.lastIndex { $0.state == .done } ?? items.indices.last!
            items.remove(at: oldest)
        }
        if items.contains(item) { arrival = Arrival(item: item) }
        return true
    }

    /// The newest arrival since the last call, once; then nil until another arrives. Several
    /// arriving before anyone asks (during a dictation) make one glance, at the newest.
    public mutating func takeArrival() -> Arrival? {
        defer { arrival = nil }
        return arrival.flatMap { a in items.contains(a.item) ? a : nil }
    }

    /// You went to the session (clicked it, or brought its window forward).
    @discardableResult
    public mutating func clear(_ key: Key) -> Bool {
        guard let index = items.firstIndex(where: { $0.key == key }) else { return false }
        items.remove(at: index)
        if arrival?.item.key == key { arrival = nil }
        return true
    }

    /// Drops what's past its lifetime. Returns whether the list changed.
    @discardableResult
    public mutating func expire(at now: Date) -> Bool {
        let before = items.count
        items.removeAll { Self.expiry(of: $0) <= now }
        return items.count != before
    }

    /// When the next item expires, for one timer; nil when nothing waits.
    public var nextExpiry: Date? { items.map(Self.expiry).min() }

    static func expiry(of item: Item) -> Date {
        item.since.addingTimeInterval(item.state == .needsYou ? needsYouLifetime : doneLifetime)
    }

    private mutating func sort() {
        items.sort { a, b in
            if (a.state == .needsYou) != (b.state == .needsYou) { return a.state == .needsYou }
            return a.since > b.since
        }
    }
}
