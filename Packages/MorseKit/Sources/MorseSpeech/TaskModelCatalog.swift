import Foundation
import MorseCore
import MorseModels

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
    case fish(String)
    case off(ProviderTask)

    public var task: ProviderTask {
        switch self {
        case .speech: .speech
        case .assistant: .assistant
        case .cleanup, .planCleanup, .localCleanup: .cleanup
        case .voice, .fish: .voice
        case .off(let task): task
        }
    }

    public var item: ProviderItem? {
        switch self {
        case .assistant(let choice): choice.connection.item
        case .cleanup(let provider, _, _): .api(provider)
        case .planCleanup(let id, _): .chatGPT(id)
        case .speech, .voice, .localCleanup: .onDevice
        case .fish: .fish
        case .off: nil
        }
    }

    public var id: String {
        switch self {
        case .speech(let model): model.id
        case .assistant(let choice): choice.modelID
        case .cleanup(_, let id, _), .fish(let id), .planCleanup(_, let id): id
        case .localCleanup(let model): model.rawValue
        case .voice(let voice): voice.name
        case .off: ""
        }
    }
}

extension ProviderItem {
    public func supports(_ task: ProviderTask) -> Bool {
        switch self {
        case .onDevice: true
        case .api(.openAI), .api(.anthropic), .chatGPT: task == .cleanup || task == .assistant
        case .api: task == .cleanup
        case .fish: task == .voice
        case .exa: false
        case .local, .codex, .claudeCode, .antigravity: task == .assistant
        }
    }
}

extension ProviderSettings {
    /// Local is permanent. ChatGPT has a single entry point until there's an account.
    /// Editable server presets only appear here after setup.
    public var visibleProviders: [ProviderItem] {
        let connected = configured
        var result: [ProviderItem] = [.onDevice]
        let accounts = connected.filter { $0.cloud == .chatGPT }
        if !accounts.isEmpty {
            result += accounts
        } else if AssistantSettings.Cloud.available.contains(.chatGPT) {
            result.append(.chatGPT(nil))
        }
        return result + connected.filter { $0.cloud != .chatGPT }
    }

    public func items(for task: ProviderTask, localReady: Bool = true) -> [ProviderItem] {
        let items = visibleProviders.filter { $0.supports(task) }
        let plans = items.filter { $0.cloud == .chatGPT && profile($0)?.status == .ready }
        let remaining = items.filter { !plans.contains($0) && $0 != .onDevice }
        let ready = remaining.filter { $0.cloud != .chatGPT && !options($0, for: task).isEmpty && problem($0) == nil }
        let available = localReady ? [.onDevice] + ready : ready + [.onDevice]
        return plans + available + remaining.filter { !ready.contains($0) }
    }

    /// An unavailable Assistant model must not replace working models in other rows.
    public func problem(for task: ProviderTask) -> String? {
        switch task {
        case .speech: return nil
        case .voice: return assistant.voice == .fishAudio ? problem(.fish) : nil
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
        case .voice: return assistant.voice == .mac ? .voice(assistant.localVoice) : .fish(assistant.fishVoice)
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
        if case .fish("") = choice { return "Default voice" }
        if case .speech(let model) = choice { return model.name }
        if choice.item == .onDevice, let model = LocalTextModel(rawValue: choice.id) { return model.name }
        if let item = choice.item, let source = connection(item),
            let name = catalogs[source]?.first(where: { $0.id == choice.id })?.name
        {
            return name
        }
        if case .api(let provider) = choice.item { return provider.model(choice.id)?.name ?? choice.id }
        if choice.item?.cloud == .chatGPT || choice.item == .codex {
            return CleanupProvider.openAI.model(choice.id)?.name ?? (choice.id.isEmpty ? "Choose a model" : choice.id)
        }
        return choice.id
    }

    public func options(_ item: ProviderItem, for task: ProviderTask) -> [ProviderChoice] {
        guard item.supports(task) else { return [] }
        if item == .onDevice {
            switch task {
            case .speech: return SpeechModel.all.map(ProviderChoice.speech)
            case .assistant: return [.assistant(.init(connection: .onDevice, modelID: LocalTextModel.qwen.rawValue))]
            case .cleanup:
                return LocalTextModel.appleAvailable
                    ? [.localCleanup(.apple), .localCleanup(.qwen)] : [.localCleanup(.qwen)]
            case .voice: return LocalVoice.allCases.map(ProviderChoice.voice)
            }
        }
        switch task {
        case .assistant:
            return assistantOptions(item).map(ProviderChoice.assistant)
        case .cleanup:
            if case .chatGPT(let id?) = item, profile(item)?.status == .ready {
                return (catalogs[.chatGPT(id)] ?? []).map { .planCleanup(id, $0.id) }
            }
            guard case .api(let provider) = item, canUse(provider) else { return [] }
            var ids = provider.models.map(\.id)
            let saved = cleanup.model(for: provider)
            if !saved.isEmpty && !ids.contains(saved) && provider.api != .anthropicMessages {
                ids.insert(saved, at: 0)
            }
            return ids.map { .cleanup(provider, $0, cleanup.address(for: provider)) }
        case .voice: return item == .fish && hasKey(.fish) ? [.fish(assistant.fishVoice)] : []
        case .speech: return []
        }
    }

    /// Prefer the fast model for edits and the more capable one for answers. Never
    /// invent a model ID on an account whose list is missing or different.
    public func recommended(
        from item: ProviderItem, appleAvailable: Bool = LocalTextModel.appleAvailable
    ) -> [ProviderChoice] {
        if item == .onDevice {
            return [
                .speech(.standard), .localCleanup(appleAvailable ? .apple : .qwen),
                .assistant(.init(connection: .onDevice, modelID: LocalTextModel.qwen.rawValue)), .voice(.kokoro),
            ]
        }
        return ProviderTask.allCases.compactMap { task in
            let choices = options(item, for: task)
            let desired: String?
            switch item {
            case .api(.openAI), .chatGPT:
                desired = task == .cleanup ? CleanupModel.gptLuna.id : CleanupModel.gptTerra.id
            case .api(.anthropic):
                desired = task == .cleanup ? CleanupModel.claudeHaiku.id : CleanupModel.claudeSonnet.id
            case .api(let provider): desired = provider.models.first?.id
            default: desired = nil
            }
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
        case .planCleanup(let id, let model):
            return profile(.chatGPT(id))?.status == .ready
                && catalogs[.chatGPT(id)]?.contains { $0.id == model } == true
        case .localCleanup(let model):
            if model == .apple { return LocalTextModel.appleAvailable }
            return canUse(ModelSelection(connection: .onDevice, modelID: model.rawValue))
        case .cleanup(let provider, let id, let address):
            return !id.isEmpty && canUse(provider) && cleanup.address(for: provider) == address
                && (provider.api != .anthropicMessages || provider.model(id) != nil)
        case .fish: return hasKey(.fish)
        case .voice, .speech: return true
        case .off(let task): return task == .cleanup || task == .assistant
        }
    }
}
