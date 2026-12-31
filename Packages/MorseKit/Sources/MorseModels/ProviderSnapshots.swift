#if DEBUG
    import Foundation

    extension ProviderSettings {
        /// A made-up model list, for snapshots. Nothing is requested.
        public func showForSnapshot(_ source: ProviderConnection, models: [(id: String, name: String)]) {
            catalogs[source] = models.map { ProviderModel(id: $0.id, name: $0.name) }
        }
    }
#endif
