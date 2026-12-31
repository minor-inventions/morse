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

    public enum Recovery: Sendable, Equatable { case partial, unreadable }

    /// Decode each row independently. A newer or malformed row can't discard its neighbors.
    /// Chats from earlier versions are read apart, and never take a dictation's place.
    private enum Row: Codable {
        case dictation(RecentDictations.Entry)
        case oldChat(OldChat)
        case unknown

        init(from decoder: any Decoder) {
            if let chat = try? OldChat(from: decoder) {
                self = .oldChat(chat)
            } else {
                self = (try? RecentDictations.Entry(from: decoder)).map(Row.dictation) ?? .unknown
            }
        }

        func encode(to encoder: any Encoder) throws {
            switch self {
            case .dictation(let entry): try entry.encode(to: encoder)
            case .oldChat(let chat): try chat.encode(to: encoder)
            case .unknown: break
            }
        }
    }

    /// A missing file is normal. If nothing could be recovered, leave the original alone
    /// until the user explicitly clears history. Dictation continues in memory either way.
    public func load(
        now: Date = .now, chatAge: TimeInterval = RecentDictations.chatAgeDefault, onPruneFailure: () -> Void = {}
    ) -> RecentDictations {
        var empty = RecentDictations(entries: [], oldChats: [], now: now, chatAge: chatAge)
        let rows: [Row]
        do {
            rows = try JSONDecoder().decode([Row].self, from: Data(contentsOf: url))
        } catch CocoaError.fileReadNoSuchFile {
            return empty
        } catch {
            empty.recovery = .unreadable
            return empty
        }
        var entries: [RecentDictations.Entry] = []
        var chats: [OldChat] = []
        for row in rows {
            switch row {
            case .dictation(let entry): entries.append(entry)
            case .oldChat(let chat): chats.append(chat)
            case .unknown: break
            }
        }
        var recent = RecentDictations(entries: entries, oldChats: chats, now: now, chatAge: chatAge)
        let read = entries.count + chats.count
        if read != rows.count { recent.recovery = read == 0 ? .unreadable : .partial }
        // Remove expired words from disk even if there is never another dictation.
        if recent.entries.count != entries.count || recent.oldChats != chats.sorted(by: { $0.date > $1.date }) {
            do { try save(recent, now: now) } catch { onPruneFailure() }
        }
        return recent
    }

    /// Recheck age on every write. Saving may have been off for a week, or a retry delayed.
    /// The new file is owner-only from the moment it exists, then takes the old one's
    /// place in one step: never readable by others, never half written. An empty history has no file.
    public func save(_ recent: RecentDictations, now: Date = .now) throws {
        guard recent.recovery != .unreadable else { throw CocoaError(.fileReadCorruptFile) }
        var recent = recent
        recent.prune(now: now)
        let saved =
            recent.entries.map { (date: $0.date, row: Row.dictation($0)) }
            + recent.oldChats.map { (date: $0.date, row: Row.oldChat($0)) }
        guard !saved.isEmpty else { return try clear() }
        try PrivateFile.write(JSONEncoder().encode(saved.sorted { $0.date > $1.date }.map(\.row)), to: url)
    }

    /// Deletes the file. Already gone is fine.
    public func clear() throws {
        try PrivateFile.remove(url)
    }

    /// The Assistant's files that earlier versions kept beside history: its timings, what it
    /// remembered about you and saved workflows. Clearing history takes them too, and nothing
    /// else does. Already gone is fine.
    // ponytail: remove once every supported version is one without the Assistant.
    public func clearOldAssistantFiles() throws {
        let folder = url.deletingLastPathComponent()
        var failure: (any Error)?
        for name in ["turns.jsonl", "agent-steps.jsonl", "agent-steps.jsonl.old", "about-you.json", "workflows.json"] {
            do { try PrivateFile.remove(folder.appendingPathComponent(name)) } catch { failure = error }
        }
        if let failure { throw failure }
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
