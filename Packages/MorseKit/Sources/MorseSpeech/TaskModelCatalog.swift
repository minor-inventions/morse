import Foundation
import MorseCore
import MorseModels

public enum ProviderTask: String, CaseIterable, Sendable {
    case speech = "Speech to text", cleanup = "Cleanup", summaries = "Meeting summaries", polish = "Polish with Claude"
}

/// A concrete model, including its billing identity. A draft changes nothing by itself.
public enum ProviderChoice: Equatable, Sendable {
    case speech(SpeechModel)
    /// Claude Code, for polishing one past dictation when asked.
    case polish(String)
    case cleanup(CleanupProvider, String, String)
    case planCleanup(UUID, String)
    case localCleanup(LocalTextModel)
    case summary(SummaryModel)
    case off(ProviderTask)

    public var task: ProviderTask {
        switch self {
        case .speech: .speech
        case .polish: .polish
        case .cleanup, .planCleanup, .localCleanup: .cleanup
        case .summary: .summaries
        case .off(let task): task
        }
    }

    public var item: ProviderItem? {
        switch self {
        case .polish: .claudeCLI
        case .cleanup(let provider, _, _): .api(provider)
        case .planCleanup(let id, _): .chatGPT(id)
        case .speech, .localCleanup: .onDevice
        case .summary(let model): model.item
        case .off: nil
        }
    }

    public var id: String {
        switch self {
        case .speech(let model): model.id
        case .cleanup(_, let id, _), .planCleanup(_, let id), .polish(let id): id
        case .localCleanup(let model): model.rawValue
        case .summary(let model): model.id
        case .off: ""
        }
    }
}

extension ProviderItem {
    public func supports(_ task: ProviderTask) -> Bool {
        switch task {
        case .speech: self == .onDevice
        case .cleanup, .summaries: supportsModel(.cleanup)
        case .polish: supportsModel(.polish)
        }
    }
}

extension ProviderSettings {
    /// What **Other providers…** offers for `task` (every task when nil): accounts and
    /// servers that can be added, never Local or an account already signed in.
    public func addable(for task: ProviderTask?) -> [ProviderItem] {
        all.filter { item in
            if case .chatGPT(.some) = item { return false }
            if let task, !item.supports(task) { return false }
            return item != .onDevice
        }
    }

    /// Local is permanent. ChatGPT has a single entry point until there's an account.
    /// Editable server presets only appear here after setup.
    public var visibleProviders: [ProviderItem] {
        let connected = configured
        var result: [ProviderItem] = [.onDevice]
        let accounts = connected.filter { $0.isChatGPT }
        if !accounts.isEmpty {
            result += accounts
        } else {
            result.append(.chatGPT(nil))
        }
        return result + connected.filter { !$0.isChatGPT }
    }

    /// More than one thing to pick for `task`, here or from a provider that could be added:
    /// a row with a single choice has nothing to show.
    public func hasChoice(for task: ProviderTask) -> Bool {
        options(.onDevice, for: task).count + addable(for: task).count > 1
    }

    public func items(for task: ProviderTask, localReady: Bool = true) -> [ProviderItem] {
        let items = visibleProviders.filter { $0.supports(task) }
        let plans = items.filter { $0.isChatGPT && profile($0)?.status == .ready }
        let remaining = items.filter { !plans.contains($0) && $0 != .onDevice }
        let ready = remaining.filter { !$0.isChatGPT && !options($0, for: task).isEmpty && problem($0) == nil }
        let local: [ProviderItem] = items.contains(.onDevice) ? [.onDevice] : []
        let available = localReady ? local + ready : ready + local
        return plans + available + remaining.filter { !ready.contains($0) }
    }

    /// An unavailable model must not replace working models in other rows.
    public func problem(for task: ProviderTask) -> String? {
        switch task {
        case .speech: return nil
        case .polish: return problem(.claudeCLI)
        case .summaries:
            let model = summaryModel
            guard model != .onThisMac else { return nil }
            return problem(model.item, checkingCatalog: false) ?? (canUseSummary(model) ? nil : "Choose a model")
        case .cleanup:
            guard cleanup.enabled, let item = cleanup.source else { return nil }
            if let issue = problem(item, checkingCatalog: false) { return issue }
            if cleanup.model.isEmpty { return "Choose a model" }
            if item == .onDevice {
                guard let model = LocalTextModel(rawValue: cleanup.model) else { return "Choose a model" }
                if !isValid(.localCleanup(model)) {
                    return model == .apple ? "Apple Intelligence unavailable" : "Download " + model.name
                }
            }
            return nil
        }
    }

    public func current(_ task: ProviderTask, speech: SpeechModel) -> ProviderChoice {
        switch task {
        case .speech: return .speech(speech)
        case .summaries: return .summary(summaryModel)
        case .polish:
            if !accounts.claudeModel.isEmpty { return .polish(accounts.claudeModel) }
        case .cleanup:
            if cleanup.enabled {
                if let provider = cleanup.provider { return .cleanup(provider, cleanup.model, cleanup.address) }
                if case .chatGPT(let id?) = cleanup.source { return .planCleanup(id, cleanup.model) }
                if cleanup.source == .onDevice, let local = LocalTextModel(rawValue: cleanup.model) {
                    return .localCleanup(local)
                }
            }
        }
        return .off(task)
    }

    public func title(_ item: ProviderItem?) -> String {
        guard let item else { return "Off" }
        if let profile = profile(item) { return "ChatGPT · " + accountLabel(profile) }
        if case .api(let provider) = item, provider.editableAddress,
            let host = CleanupSettings.server(at: cleanup.address(for: provider))?.host()
        {
            if cleanup.needsKey(for: provider) { return host }
            return provider == .other ? "Local server" : provider.name
        }
        return item.name
    }

    public func accountLabel(_ profile: ChatGPTAccount) -> String {
        accounts.chatGPTIDs.count > 1 ? profile.label : profile.name
    }

    public func label(_ choice: ProviderChoice) -> String {
        if case .speech(let model) = choice { return model.name }
        if choice == .summary(.onThisMac) { return "On this Mac" }
        if choice.item == .onDevice, let model = LocalTextModel(rawValue: choice.id) { return model.name }
        if let item = choice.item, let source = connection(item),
            let name = catalogs[source]?.first(where: { $0.id == choice.id })?.name, name != choice.id
        {
            return name
        }
        if case .api(let provider) = choice.item { return provider.anyModel(choice.id)?.name ?? choice.id }
        if choice.item?.isChatGPT == true {
            return CleanupProvider.openAI.anyModel(choice.id)?.name
                ?? (choice.id.isEmpty ? "Choose a model" : choice.id)
        }
        return choice.id
    }

    public func options(_ item: ProviderItem, for task: ProviderTask) -> [ProviderChoice] {
        guard item.supports(task) else { return [] }
        if item == .onDevice {
            switch task {
            case .speech: return LocalModelOption.speechOptions.compactMap(\.choice)
            case .polish: return []
            case .cleanup: return LocalModelOption.cleanupOptions.compactMap(\.choice)
            case .summaries: return [.summary(.onThisMac)]
            }
        }
        switch task {
        case .polish: return models(.claudeCLI, for: .polish).map { .polish($0.id) }
        case .cleanup:
            if case .chatGPT(let id?) = item, profile(item)?.status == .ready {
                return models(.chatGPT(id), for: .cleanup).map { .planCleanup(id, $0.id) }
            }
            guard case .api(let provider) = item, canUse(provider) else { return [] }
            if ProviderConnection.api(provider).requiresCatalog, catalogs[.api(provider)] != nil {
                return models(.api(provider), for: .cleanup).map {
                    .cleanup(provider, $0.id, cleanup.address(for: provider))
                }
            }
            var ids = provider.models.map(\.id)
            let saved = cleanup.model(for: provider)
            if !saved.isEmpty && !ids.contains(saved) && provider.api != .anthropicMessages {
                ids.insert(saved, at: 0)
            }
            return ids.map { .cleanup(provider, $0, cleanup.address(for: provider)) }
        case .summaries: return summaryOptions(item).map { .summary($0) }
        case .speech: return []
        }
    }

    /// Prefer the fast model for edits. Never
    /// invent a model ID on an account whose list is missing or different.
    public func recommended(
        from item: ProviderItem, appleAvailable: Bool = LocalTextModel.appleAvailable
    ) -> [ProviderChoice] {
        if item == .onDevice {
            return [
                .speech(.standard), .localCleanup(appleAvailable ? .apple : .downloaded), .summary(.onThisMac),
            ]
        }
        let models: [CleanupModel]
        switch item {
        case .api(let provider):
            // Catalog order is not a recommendation. Never choose an arbitrary paid model.
            if provider.catalog == .openRouter { return [] }
            models = provider.models
        case .chatGPT: models = CleanupProvider.openAI.models
        case .claudeCLI, .onDevice: return []
        }
        // A successful API catalog constrains recommendations. An explicit
        // manual choice can still use an unlisted deployment ID.
        let advertised = connection(item).flatMap { catalogs[$0] }.map { Set($0.map(\.id)) }
        return ProviderTask.allCases.compactMap { task in
            if task == .summaries { return recommendedSummary(from: item).map { .summary($0) } }
            let choices = options(item, for: task).filter { advertised?.contains($0.id) ?? true }
            return choices.first { $0.id == models.first?.id } ?? choices.first
        }
    }
}

/// Where Settings goes once an account or key is connected.
public enum AfterConnecting: Equatable, Sendable {
    /// Back to the task it was connected for.
    case task(ProviderTask)
    /// What Morse recommends using it for. Nothing changes until the user confirms.
    case review
    /// The account's own page.
    case connection
}

extension ProviderSettings {
    /// `task` is the page the user came from, nil from Accounts. `known` is whether the account was already
    /// here before this sign-in or key.
    public func next(after item: ProviderItem, from task: ProviderTask?, known: Bool) -> AfterConnecting {
        if let task { return .task(task) }
        guard !known, usedFor(item).isEmpty else { return .connection }
        // Some recommendations wait for the account's model list, which the review loads.
        let waiting = recommendsSummaries(item) && connection(item).map(hasCatalog) == false
        let differs = recommended(from: item).contains { $0 != current($0.task, speech: .standard) }
        return waiting || differs ? .review : .connection
    }
}

extension ProviderSettings {
    /// Recheck the destination and credential before applying the first item in a batch.
    /// The UI also checks any pending downloads and changes to permissions.
    public func isValid(_ choice: ProviderChoice) -> Bool {
        switch choice {
        case .polish(let model): return canUseClaude(model)
        case .planCleanup(let id, let model): return canSelectPlanCleanup(id, model: model)
        case .localCleanup(let model): return canSelectLocalCleanup(model)
        case .cleanup(let provider, let id, let address):
            return cleanupID(provider, model: id, address: address) != nil
        case .summary(let model): return canUseSummary(model)
        case .speech: return true
        // Notes are always written: on this Mac when nothing else is picked.
        case .off(let task): return task != .speech && task != .summaries
        }
    }
}
