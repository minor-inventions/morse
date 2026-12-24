import MorseDo

/// The names of the apps on this Mac, ready before a request needs them: read when the shortcut
/// goes down or the chat opens, and kept in memory only.
@MainActor
final class KnownApps {
    /// The most recently used first.
    private(set) var names: [String] = []

    @discardableResult
    func refresh() -> Task<[String], Never> {
        Task {
            let found = await MacWorkspace().spokenAppNames()
            names = found.reversed()
            return found
        }
    }
}
