import Foundation
import MorseCore
import MorseModels
import MorseVoice

public enum ProviderTask: String, CaseIterable, Sendable {
    case speech = "Speech to text", cleanup = "Cleanup", assistant = "Assistant", voice = "Voice"
}

/// A concrete model, including its billing identity. A draft changes nothing by itself.
public enum ProviderChoice: Equatable, Sendable {
    case speech(SpeechModel)
    case assistant(ModelSelection)
    case cleanup(CleanupProvider, String, String)
    case planCleanup(UUID, String)
    case localCleanup(LocalTextModel)
    case voice(LocalVoice)
    case off(ProviderTask)

    public var task: ProviderTask {
        switch self {
        case .speech: .speech
        case .assistant: .assistant
        case .cleanup, .planCleanup, .localCleanup: .cleanup
        case .voice: .voice
        case .off(let task): task
        }
    }

    public var item: ProviderItem? {
        switch self {
        case .assistant(let choice): choice.connection.item
        case .cleanup(let provider, _, _): .api(provider)
        case .planCleanup(let id, _): .chatGPT(id)
        case .speech, .voice, .localCleanup: .onDevice
        case .off: nil
        }
    }

    public var id: String {
        switch self {
        case .speech(let model): model.id
        case .assistant(let choice): choice.modelID
        case .cleanup(_, let id, _), .planCleanup(_, let id): id
        case .localCleanup(let model): model.rawValue
        case .voice(let voice): voice.name
        case .off: ""
        }
    }
}

extension ProviderItem {
    public func supports(_ task: ProviderTask) -> Bool {
        switch task {
        case .speech, .voice: self == .onDevice
        case .cleanup: supportsModel(.cleanup)
        case .assistant: supportsModel(.assistant)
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
        let accounts = connected.filter { $0.cloud == .chatGPT }
        if !accounts.isEmpty {
            result += accounts
        } else {
            result.append(.chatGPT(nil))
        }
        return result + connected.filter { $0.cloud != .chatGPT }
    }

    /// More than one thing to pick for `task`, here or from a provider that could be added:
    /// a row with a single choice has nothing to show.
    public func hasChoice(for task: ProviderTask) -> Bool {
        options(.onDevice, for: task).count + addable(for: task).count > 1
    }

    public func items(for task: ProviderTask, localReady: Bool = true) -> [ProviderItem] {
        let items = visibleProviders.filter { $0.supports(task) }
        let plans = items.filter { $0.cloud == .chatGPT && profile($0)?.status == .ready }
        let remaining = items.filter { !plans.contains($0) && $0 != .onDevice }
        let ready = remaining.filter { $0.cloud != .chatGPT && !options($0, for: task).isEmpty && problem($0) == nil }
        let local: [ProviderItem] = items.contains(.onDevice) ? [.onDevice] : []
        let available = localReady ? local + ready : ready + local
        return plans + available + remaining.filter { !ready.contains($0) }
    }

    /// An unavailable Assistant model must not replace working models in other rows.
    public func problem(for task: ProviderTask) -> String? {
        switch task {
        case .speech, .voice: return nil
        case .assistant: return assistant.selectedItem.flatMap { problem($0) }
        case .cleanup:
            guard cleanup.enabled, let item = cleanup.source else { return nil }
            if let issue = problem(item, checkingAssistant: false) { return issue }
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
        case .assistant:
            if let choice = assistant.selection { return .assistant(choice) }
        case .cleanup:
            if cleanup.enabled {
                if let provider = cleanup.provider { return .cleanup(provider, cleanup.model, cleanup.address) }
                if case .chatGPT(let id?) = cleanup.source { return .planCleanup(id, cleanup.model) }
                if cleanup.source == .onDevice, let local = LocalTextModel(rawValue: cleanup.model) {
                    return .localCleanup(local)
                }
            }
        case .voice: return .voice(assistant.localVoice)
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
        assistant.chatGPTIDs.count > 1 ? profile.label : profile.name
    }

    public func label(_ choice: ProviderChoice) -> String {
        if case .speech(let model) = choice { return model.downloadModel.name }
        if choice.item == .onDevice, let model = LocalTextModel(rawValue: choice.id) { return model.name }
        if let item = choice.item, let source = connection(item),
            let name = catalogs[source]?.first(where: { $0.id == choice.id })?.name
        {
            return name
        }
        if case .api(let provider) = choice.item { return provider.model(choice.id)?.name ?? choice.id }
        if choice.item?.cloud == .chatGPT {
            return CleanupProvider.openAI.model(choice.id)?.name ?? (choice.id.isEmpty ? "Choose a model" : choice.id)
        }
        return choice.id
    }

    public func options(_ item: ProviderItem, for task: ProviderTask, ultraMode: UltraMode = .english)
        -> [ProviderChoice]
    {
        guard item.supports(task) else { return [] }
        if item == .onDevice {
            switch task {
            case .speech: return LocalModelOption.speechOptions(ultraMode: ultraMode).compactMap(\.choice)
            case .assistant: return []
            case .cleanup:
                return LocalTextModel.appleAvailable
                    ? [.localCleanup(.apple), .localCleanup(.downloaded)] : [.localCleanup(.downloaded)]
            case .voice: return LocalVoice.allCases.map(ProviderChoice.voice)
            }
        }
        switch task {
        case .assistant:
            return assistantOptions(item).map(ProviderChoice.assistant)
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
        case .voice, .speech: return []
        }
    }

    /// Prefer the fast model for edits and the more capable one for answers. Never
    /// invent a model ID on an account whose list is missing or different.
    public func recommended(
        from item: ProviderItem, appleAvailable: Bool = LocalTextModel.appleAvailable
    ) -> [ProviderChoice] {
        if item == .onDevice {
            return [
                .speech(.standard), .localCleanup(appleAvailable ? .apple : .downloaded), .voice(.kokoro),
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
            let choices = options(item, for: task).filter { advertised?.contains($0.id) ?? true }
            let desired = task == .assistant ? models.dropFirst().first?.id : models.first?.id
            return choices.first { $0.id == desired } ?? choices.first
        }
    }
}

extension ProviderSettings {
    /// Recheck the destination and credential before applying the first item in a batch.
    /// The UI also checks any pending downloads and changes to permissions.
    public func isValid(_ choice: ProviderChoice) -> Bool {
        switch choice {
        case .assistant(let selection): return canUse(selection)
        case .planCleanup(let id, let model): return canSelectPlanCleanup(id, model: model)
        case .localCleanup(let model): return canSelectLocalCleanup(model)
        case .cleanup(let provider, let id, let address):
            return cleanupID(provider, model: id, address: address) != nil
        case .voice, .speech: return true
        case .off(let task): return task == .cleanup || task == .assistant
        }
    }
}
