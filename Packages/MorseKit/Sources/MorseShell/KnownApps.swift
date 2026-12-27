import MorseDictation
import MorseDo

/// The names of the apps on this Mac for a request: read when the shortcut goes down or the chat
/// opens, and kept in memory only.
@MainActor
public final class KnownApps {
    /// A request goes without the names rather than wait longer for them.
    static let longestWait: Duration = .milliseconds(500)

    private let scan: @Sendable () async -> [String]
    private var latest: Task<[String], Never>?

    /// `scan` gives the most recently used last, as the speech model wants them.
    public init(scan: @escaping @Sendable () async -> [String] = { await MacWorkspace().spokenAppNames() }) {
        self.scan = scan
    }

    @discardableResult
    public func refresh() -> Task<[String], Never> {
        let next = Task.detached { [scan] in await scan() }
        latest = next
        return next
    }

    /// The names from the newest scan once it's done, the most recently used first. Called when a model
    /// is about to be asked, so a request sent straight after the chat opens still has them.
    public func names() async -> [String] {
        await Context.ready(latest ?? refresh(), within: Self.longestWait)?.reversed() ?? []
    }
}
