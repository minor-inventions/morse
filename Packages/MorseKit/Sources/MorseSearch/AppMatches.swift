/// The apps to show for what's typed. Names match right away, so Return never waits. A description
/// takes the search model, and its matches count only for the lookup that found them.
public struct AppMatches: Sendable {
    /// One question for the model. It changes when search is turned back on or the model finishes
    /// downloading, so the same words are asked again.
    public struct Lookup: Equatable, Sendable {
        let typed: String
        let apps: [InstalledApp.ID]
        let index: Int

        /// `index` says which run of the search model answers, nil while there is none. Nil too
        /// when a name already matches.
        public init?(_ typed: String, in apps: [InstalledApp], index: Int?) {
            guard let index, AppSearch.named(typed, in: apps).isEmpty else { return nil }
            self.typed = typed
            self.apps = apps.map(\.id)
            self.index = index
        }
    }

    private var lookup: Lookup?
    private var found: [InstalledApp] = []

    public init() {}

    public mutating func found(_ apps: [InstalledApp], for lookup: Lookup) {
        self.lookup = lookup
        found = apps
    }

    public func shown(for typed: String, in apps: [InstalledApp], index: Int?) -> [InstalledApp] {
        let named = AppSearch.named(typed, in: apps)
        guard named.isEmpty, let lookup, lookup == Lookup(typed, in: apps, index: index) else { return named }
        return found
    }
}
