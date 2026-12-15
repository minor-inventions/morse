import Foundation

extension ProviderSettings {
    /// Connection management needs the scope of a credential change, including
    /// other presets on the same host. An assignment itself belongs to one preset.
    public func usingSameKey(as item: ProviderItem) -> [String] {
        guard let key = account(item) else { return usedFor(item) }
        var jobs = usedFor(item)
        if assistant.connection?.keyAccount == key && !jobs.contains("Assistant") { jobs.append("Assistant") }
        if cleanup.enabled && cleanup.account == key && !jobs.contains("Cleanup") { jobs.append("Cleanup") }
        return jobs
    }

    /// A successful check can offer a catalog before the first model is chosen. A list of models on one account still counts as one choice.
    public var quickItems: [ProviderItem] {
        guard assistant.isOn, let current = assistant.selection else { return [] }
        let ready = (all + [.onDevice]).filter { item in
            if item == .local && !assistant.hasLocalChoice { return false }
            guard let source = connection(item) else { return false }
            let id = catalogs[source]?.first?.id ?? assistant.model(for: source)
            return canUse(ModelSelection(connection: source, modelID: id))
        }
        return ready.count > 1 && ready.contains(current.connection.item) ? ready : []
    }

    public func quickSwitch(_ choice: ModelSelection, revision: Int, busy: Bool) -> Bool {
        guard !busy, assistant.selectionRevision == revision,
            quickItems.contains(choice.connection.item),
            assistantOptions(choice.connection.item).contains(choice)
        else { return false }
        return select(choice)
    }
}

extension ProviderSettings {
    public func selectPlanCleanup(_ id: UUID, model: String) -> Bool {
        guard profile(.chatGPT(id))?.status == .ready, !model.isEmpty,
            catalogs[.chatGPT(id)]?.contains(where: { $0.id == model }) == true
        else { return false }
        cleanup.use(.chatGPT(id), model: model)
        return true
    }

    /// Keep the account when a successfully refreshed catalog removes its model.
    /// A failed or cancelled refresh leaves the user's selection untouched.
    func checkCleanupCatalog(_ source: ProviderConnection, list: [ProviderModel]) {
        guard case .chatGPT = source, cleanup.source == source.item, !cleanup.model.isEmpty,
            !list.contains(where: { $0.id == cleanup.model })
        else { return }
        cleanup.model = ""
    }
}
