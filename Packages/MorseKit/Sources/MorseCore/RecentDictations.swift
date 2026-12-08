import Foundation

/// What you said since Morse started, newest first, for Home in the Morse window.
/// Held in memory only: never written to disk or logged, and gone when Morse quits.
public struct RecentDictations: Sendable {
    public struct Entry: Identifiable, Sendable, Equatable {
        public let id: Int
        public let text: String
        /// The app in front when the key went down: where the text went.
        public let app: String
        /// That app's bundle ID, when macOS gave one: for its icon.
        public let bundleID: String?
        public let date: Date

        /// The text as one paragraph, for a row of one or two lines: line breaks and
        /// runs of spaces become one space.
        public var preview: String {
            text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        }
    }

    /// How long ago a dictation was, for the menu bar popover: "now", minutes, then the
    /// time of day, then the day.
    public enum Age: Equatable, Sendable {
        /// Under a minute ago (or a clock that moved back).
        case now
        case minutes(Int)
        /// An hour or more ago, earlier today.
        case today(Date)
        /// Before today.
        case earlier(Date)

        public init(of date: Date, now: Date = .now, calendar: Calendar = .current) {
            let seconds = now.timeIntervalSince(date)
            if seconds < 60 {
                self = .now
            } else if seconds < 3600 {
                self = .minutes(Int(seconds / 60))
            } else if calendar.isDate(date, inSameDayAs: now) {
                self = .today(date)
            } else {
                self = .earlier(date)
            }
        }
    }

    /// Enough to find what you lost a minute ago, without becoming a history.
    public static let limit = 50

    public private(set) var entries: [Entry] = []
    private var count = 0

    public init() {}

    public mutating func add(_ text: String, app: String, bundleID: String? = nil, at date: Date = .now) {
        count += 1
        entries.insert(Entry(id: count, text: text, app: app, bundleID: bundleID, date: date), at: 0)
        if entries.count > Self.limit { entries.removeLast(entries.count - Self.limit) }
    }
}
