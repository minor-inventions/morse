import Foundation

/// What you said since Morse started, newest first, for Home in the Morse window.
/// Held in memory only: never written to disk or logged, and gone when Morse quits.
public struct RecentDictations: Sendable {
    public struct Entry: Identifiable, Sendable, Equatable {
        public let id: Int
        public let text: String
        /// The app in front when the key went down: where the text went.
        public let app: String
        public let date: Date
    }

    /// Enough to find what you lost a minute ago, without becoming a history.
    public static let limit = 50

    public private(set) var entries: [Entry] = []
    private var count = 0

    public init() {}

    public mutating func add(_ text: String, app: String, at date: Date = .now) {
        count += 1
        entries.insert(Entry(id: count, text: text, app: app, date: date), at: 0)
        if entries.count > Self.limit { entries.removeLast(entries.count - Self.limit) }
    }
}
