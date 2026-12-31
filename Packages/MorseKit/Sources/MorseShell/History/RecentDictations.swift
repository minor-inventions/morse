import Foundation

/// What you said, newest first, for Home and the menu bar popover. Kept in
/// `HistoryFile` on this Mac when history is on, for a week and at most 500. Never logged.
public struct RecentDictations: Sendable, Equatable {
    public struct Entry: Identifiable, Sendable, Equatable, Codable {
        public let id: Int
        public let text: String
        /// The app in front when the key went down: where the text went.
        public let app: String
        /// That app's bundle ID, when macOS gave one: for its icon.
        public let bundleID: String?
        public let date: Date

        public init(id: Int, text: String, app: String, bundleID: String?, date: Date) {
            self.id = id
            self.text = text
            self.app = app
            self.bundleID = bundleID
            self.date = date
        }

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

    /// The most dictations kept.
    public static let limit = 500
    /// The oldest a dictation gets before it's dropped.
    public static let maxAge: TimeInterval = 7 * 24 * 3600
    /// How long earlier versions kept a chat, unless the user chose `maxAge` for those too.
    public static let chatAgeDefault: TimeInterval = 30 * 24 * 3600
    let chatAge: TimeInterval

    public private(set) var entries: [Entry] = []
    /// Chats from earlier versions, on their way out.
    private(set) var oldChats: [OldChat] = []
    public internal(set) var recovery: HistoryFile.Recovery?

    /// Turning retention off gives up a damaged file but keeps this session in memory.
    public mutating func didDeleteFile() { recovery = nil }

    mutating func dropOldChats() { oldChats.removeAll() }

    /// Wake just past the first moment anything here has to go, even on an idle Mac.
    public var nextExpiry: Date? {
        let dictations = entries.map { $0.date.addingTimeInterval(Self.maxAge + 1) }
        let chats = oldChats.map { $0.date.addingTimeInterval(($0.hasDetails ? Self.maxAge : chatAge) + 1) }
        return (dictations + chats).min()
    }
    private var count = 0

    public init() { chatAge = Self.chatAgeDefault }

    /// Dictations read back from disk: sorted newest first, then pruned as of `now`.
    public init(entries: [Entry], now: Date = .now) {
        self.init(entries: entries, oldChats: [], now: now)
    }

    init(entries: [Entry], oldChats: [OldChat], now: Date, chatAge: TimeInterval = chatAgeDefault) {
        self.chatAge = chatAge
        self.entries = entries.sorted { $0.date > $1.date }
        self.oldChats = oldChats.sorted { $0.date > $1.date }
        count = (entries.map(\.id) + oldChats.map(\.id)).max() ?? 0
        prune(now: now)
    }

    public mutating func add(_ text: String, app: String, bundleID: String? = nil, at date: Date = .now) {
        count += 1
        entries.insert(Entry(id: count, text: text, app: app, bundleID: bundleID, date: date), at: 0)
        prune(now: date)
    }

    /// Home's Clear all.
    public mutating func removeAll() {
        recovery = nil
        entries.removeAll()
        oldChats.removeAll()
    }

    /// The last ID given out. Later dictations get higher ones, whatever the clock says.
    var lastID: Int { count }

    /// Drops dictations up to this ID, and never gives it or a lower one out again.
    mutating func forget(through id: Int) {
        entries.removeAll { $0.id <= id }
        count = max(count, id)
    }

    /// Drops what's too old, then all but the newest 500.
    public mutating func prune(now: Date = .now) {
        entries = Array(entries.filter { now.timeIntervalSince($0.date) <= Self.maxAge }.prefix(Self.limit))
        oldChats.removeAll { now.timeIntervalSince($0.date) > chatAge }
        for i in oldChats.indices where now.timeIntervalSince(oldChats[i].date) > Self.maxAge {
            oldChats[i].dropDetails()
        }
    }
}
