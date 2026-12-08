import Foundation

/// Where history lives: one JSON file in `~/Library/Application Support/Morse/`, which
/// iCloud doesn't sync. Readable by this user only. Nothing here logs what's in it
/// (docs/adr/0013-local-history.md).
public struct HistoryFile: Sendable {
    public let url: URL

    public init(url: URL) {
        self.url = url
    }

    /// `~/Library/Application Support/Morse/history.json`.
    public static let standard = HistoryFile(
        url: URL.applicationSupportDirectory.appendingPathComponent("Morse/history.json"))

    /// A missing or unreadable file is an empty history: dictation never fails over it.
    public func load(now: Date = .now) -> RecentDictations {
        guard let data = try? Data(contentsOf: url),
            let entries = try? JSONDecoder().decode([RecentDictations.Entry].self, from: data)
        else { return RecentDictations() }
        return RecentDictations(entries: entries, now: now)
    }

    /// Replaces the file with `recent`, already pruned by `add`.
    /// The new file is owner-only from the moment it exists, then takes the old one's
    /// place in one step: never readable by others, never half written.
    public func save(_ recent: RecentDictations) throws {
        let files = FileManager.default
        let folder = url.deletingLastPathComponent()
        if !files.fileExists(atPath: folder.path) {
            try files.createDirectory(
                at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        }
        let data = try JSONEncoder().encode(recent.entries)
        let temporary = folder.appendingPathComponent(".history-\(UUID().uuidString).json")
        // open(2) with the mode, not FileManager: that writes first and sets permissions after.
        let descriptor = open(temporary.path, O_WRONLY | O_CREAT | O_EXCL, 0o600)
        guard descriptor >= 0 else { throw CocoaError(.fileWriteUnknown) }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        do {
            try handle.write(contentsOf: data)
            try handle.close()
        } catch {
            try? files.removeItem(at: temporary)
            throw error
        }
        guard rename(temporary.path, url.path) == 0 else {
            try? files.removeItem(at: temporary)
            throw CocoaError(.fileWriteUnknown)
        }
        // A file from before this check, or one copied in, is made owner-only too.
        try files.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    /// Deletes the file. Already gone is fine.
    public func clear() throws {
        do {
            try FileManager.default.removeItem(at: url)
        } catch CocoaError.fileNoSuchFile {}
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
