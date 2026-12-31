#if DEBUG
    import Foundation

    extension ProviderSettings {
        /// A made-up model list, for snapshots. Nothing is requested.
        public func showForSnapshot(_ source: ProviderConnection, models: [(id: String, name: String)]) {
            catalogs[source] = models.map { ProviderModel(id: $0.id, name: $0.name) }
        }

        /// As if its list wouldn't load.
        public func hideForSnapshot(_ source: ProviderConnection) { catalogs[source] = nil }

        /// As if summaries had never been picked or turned down.
        public func unsettleForSnapshot() { summary.settled = false }

        public func showForSnapshot(accounts ids: [UUID]) { accounts.showForSnapshot(ids) }
    }
#endif
