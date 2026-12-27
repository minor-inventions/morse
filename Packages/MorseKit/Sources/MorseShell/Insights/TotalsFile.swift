import Foundation
import MorseCore

/// Where the daily counts live: `totals.json` beside `history.json` (`HistoryFile`), which
/// iCloud doesn't sync. Readable by this user only, kept and cleared with history (ADR 0090).
public struct TotalsFile: Sendable {
    public let url: URL

    public init(url: URL) {
        self.url = url
    }

    /// `~/Library/Application Support/Morse/totals.json`, or Morse Dev's.
    public static let standard = TotalsFile(url: AppIdentity.current.folder.appendingPathComponent("totals.json"))

    /// Read-only convenience. Use a Session when saving changes after loading.
    public func load() -> DailyTotals? {
        try? read()
    }

    private func read() throws -> DailyTotals? {
        do {
            return try JSONDecoder().decode(DailyTotals.self, from: Data(contentsOf: url))
        } catch CocoaError.fileReadNoSuchFile {
            return nil
        }
    }

    /// A week's history cannot replace months of counts after a failed read.
    public struct Session: Sendable {
        private let file: TotalsFile
        private var unreadable = false

        public init(_ file: TotalsFile) {
            self.file = file
        }

        /// Only a missing file permits a first-time backfill.
        public mutating func load() throws -> DailyTotals? {
            do {
                let saved = try file.read()
                unreadable = false
                return saved
            } catch {
                unreadable = true
                throw error
            }
        }

        public func save(_ totals: DailyTotals) throws {
            guard !unreadable else { return }
            if totals.days.isEmpty {
                try file.clear()
            } else {
                try file.save(totals)
            }
        }

        /// Explicit erasure also authorizes retries if deletion fails.
        public mutating func clear() throws {
            unreadable = false
            try file.clear()
        }
    }

    /// Owner-only from the moment it exists, replaced in one step.
    public func save(_ totals: DailyTotals) throws {
        try PrivateFile.write(JSONEncoder().encode(totals), to: url)
    }

    /// Deletes the file. Already gone is fine.
    public func clear() throws {
        try PrivateFile.remove(url)
    }
}
