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

    /// Nil when there's no file yet (or it can't be read): the caller fills it from history.
    public func load() -> DailyTotals? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(DailyTotals.self, from: data)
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
