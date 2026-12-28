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

    /// Joining Beta only discovers the executable. Leaving invalidates even an
    /// in-flight catalog request, an open selection review or an active planner.
    public func setClaudeCodeAvailable(_ available: Bool) {
        offersClaudeSetup = available
        if available {
            assistant.offerInstalledClaudeCode(
                home: FileManager.default.homeDirectoryForCurrentUser, systemRoot: URL(fileURLWithPath: "/"),
                environment: ProcessInfo.processInfo.environment)
        } else {
            assistant.installationTask?.cancel()
            defaults.removeObject(forKey: Self.claudeChoiceKey)
            guard assistant.claudeCodePath != nil else { return }
            requests[.claudeCLI] = nil
            catalogs[.claudeCLI] = nil
            issues[.claudeCLI] = nil
            assistant.withdrawClaudeCode()
            if assistant.brain == .cloud, assistant.cloud == .claudeCLI { assistant.brain = .off }
        }
    }

    /// A successful check can offer a catalog before the first model is chosen. A list of models on one account still counts as one choice.
    public var quickItems: [ProviderItem] {
        guard assistant.isOn, let current = assistant.selection else { return [] }
        let ready = all.filter { $0 != .claudeCLI && !assistantOptions($0).isEmpty }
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
    /// Batch review and single selections must validate the same destination and model.
    package func cleanupID(_ provider: CleanupProvider, model: String, address: String) -> String? {
        let id = model.trimmingCharacters(in: .whitespacesAndNewlines)
        guard address == cleanup.address(for: provider), canUse(provider), !id.isEmpty,
            provider.api != .anthropicMessages || provider.model(id) != nil,
            eligible(.api(provider), id: id, for: .cleanup, saved: cleanup.model(for: provider))
        else { return nil }
        return id
    }

    public func selectCleanup(_ provider: CleanupProvider, model: String, address: String) -> Bool {
        guard let id = cleanupID(provider, model: model, address: address) else { return false }
        cleanup.use(.api(provider), model: id)
        return true
    }

    package func canSelectPlanCleanup(_ id: UUID, model: String) -> Bool {
        profile(.chatGPT(id))?.status == .ready && !model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && models(.chatGPT(id), for: .cleanup).contains(where: { $0.id == model })
    }

    public func selectPlanCleanup(_ id: UUID, model: String) -> Bool {
        guard canSelectPlanCleanup(id, model: model) else { return false }
        cleanup.use(.chatGPT(id), model: model)
        return true
    }

    /// Keep the account when a successfully refreshed catalog removes its model.
    /// A failed or cancelled refresh leaves the user's selection untouched.
    func checkCleanupCatalog(_ source: ProviderConnection, list: [ProviderModel]) {
        guard source.requiresCatalog, cleanup.source == source.item, !cleanup.model.isEmpty,
            !list.contains(where: { $0.id == cleanup.model && $0.supports(.cleanup) })
        else { return }
        cleanup.model = ""
    }
}

extension ProviderSettings {
    public var configured: [ProviderItem] {
        all.filter { item in
            if item == .onDevice || item == .chatGPT(nil) { return false }
            if case .chatGPT = item { return true }
            if item == .claudeCLI { return catalogs[.claudeCLI] != nil || !usedFor(item).isEmpty }
            if case .api(let provider) = item, provider.editableAddress {
                // Keys are scoped to a host. An optional localhost key doesn't
                // mean every suggested port on that host is configured.
                return cleanup.hasServer(provider)
            }
            return hasKey(item) || !usedFor(item).isEmpty
        }
    }
}
