import Foundation
import MorseCore

/// Where history lives: one JSON file in `~/Library/Application Support/Morse/` (Morse Dev:
/// `Morse Dev/`, `AppIdentity`), which
/// iCloud doesn't sync. Readable by this user only. Nothing here logs what's in it.
public struct HistoryFile: Sendable {
    public let url: URL

    public init(url: URL) {
        self.url = url
    }

    /// `~/Library/Application Support/Morse/history.json`, or Morse Dev's.
    public static let standard = HistoryFile(url: AppIdentity.current.folder.appendingPathComponent("history.json"))

    public enum Recovery: Sendable, Equatable { case partial, unreadable }

    /// Decode each row independently. A newer or malformed row can't discard its neighbors.
    private struct Row: Decodable {
        let entry: RecentDictations.Entry?

        init(from decoder: any Decoder) {
            entry = try? RecentDictations.Entry(from: decoder)
        }
    }

    /// A missing file is normal. If nothing could be recovered, leave the original alone
    /// until the user explicitly clears history. Dictation continues in memory either way.
    public func load(
        now: Date = .now, chatAge: TimeInterval = RecentDictations.chatAgeDefault, onPruneFailure: () -> Void = {}
    ) -> RecentDictations {
        var empty = RecentDictations(entries: [], now: now, chatAge: chatAge)
        let rows: [Row]
        do {
            rows = try JSONDecoder().decode([Row].self, from: Data(contentsOf: url))
        } catch CocoaError.fileReadNoSuchFile {
            return empty
        } catch {
            empty.recovery = .unreadable
            return empty
        }
        let entries = rows.compactMap(\.entry)
        var recent = RecentDictations(entries: entries, now: now, chatAge: chatAge)
        if entries.count != rows.count { recent.recovery = entries.isEmpty ? .unreadable : .partial }
        // Remove expired words from disk even if there is never another dictation.
        if recent.entries != entries.sorted(by: { $0.date > $1.date }) {
            do { try save(recent, now: now) } catch { onPruneFailure() }
        }
        return recent
    }

    /// Recheck age on every write. Saving may have been off for a week, or a retry delayed.
    /// A private chat never gets here.
    /// The new file is owner-only from the moment it exists, then takes the old one's
    /// place in one step: never readable by others, never half written. An empty history has no file.
    public func save(_ recent: RecentDictations, now: Date = .now) throws {
        guard recent.recovery != .unreadable else { throw CocoaError(.fileReadCorruptFile) }
        var recent = recent
        recent.prune(now: now)
        let saved = recent.saved
        guard !saved.isEmpty else { return try clear() }
        try PrivateFile.write(JSONEncoder().encode(saved), to: url)
    }

    /// Deletes the file. Already gone is fine.
    public func clear() throws {
        try PrivateFile.remove(url)
    }

    /// The assistant's turn timings that earlier versions kept beside history (`turns.jsonl`,
    /// timings only), which clearing history takes too. Already gone is fine.
    // ponytail: remove once no supported version wrote turns.jsonl: every one is newer than W20.
    public func clearOldTimings() throws {
        try PrivateFile.remove(url.deletingLastPathComponent().appendingPathComponent("turns.jsonl"))
    }
}

/// Whether a dictation may be written to history.
public enum HistoryRule {
    /// Only with history on, and never what went to a password field or was said while
    /// macOS had secure input on (a password prompt, a terminal's Secure Keyboard Entry).
    public static func mayKeep(historyOn: Bool, secureInput: Bool, passwordField: Bool) -> Bool {
        historyOn && !secureInput && !passwordField
    }

    /// Whether it's listed on Home and in the popover for this run, history on or off:
    /// never what went to a password field or was said with secure input on.
    public static func mayList(secureInput: Bool, passwordField: Bool) -> Bool {
        !secureInput && !passwordField
    }
}
