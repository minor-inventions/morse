import MorseAgent
import MorseCore
import MorseModels
import SwiftUI

enum ProviderTask: String, CaseIterable {
    case assistant = "Assistant", cleanup = "Cleanup", voice = "Voice"
}

enum ProviderChoice: Equatable {
    case assistant(ModelSelection)
    case cleanup(CleanupProvider, String, String)
    case voice(LocalVoice)
    case fish(String)
    case off(ProviderTask)

    var item: ProviderItem? {
        switch self {
        case .assistant(let choice): choice.connection.item
        case .cleanup(let provider, _, _): .api(provider)
        case .voice: .local
        case .fish: .fish
        case .off: nil
        }
    }

    var id: String {
        switch self {
        case .assistant(let choice): choice.modelID
        case .cleanup(_, let id, _), .fish(let id): id
        case .voice(let voice): voice.name
        case .off: ""
        }
    }
}

extension ProviderSettings {
    func current(_ task: ProviderTask) -> ProviderChoice {
        switch task {
        case .assistant:
            if let choice = assistant.selection { return .assistant(choice) }
        case .cleanup:
            if cleanup.enabled, let provider = cleanup.provider {
                return .cleanup(provider, cleanup.model, cleanup.address)
            }
        case .voice: return assistant.voice == .mac ? .voice(assistant.localVoice) : .fish(assistant.fishVoice)
        }
        return .off(task)
    }

    func title(_ item: ProviderItem?) -> String {
        guard let item else { return "Off" }
        if let profile = profile(item) { return "ChatGPT · " + profile.label }
        if case .api(let provider) = item, provider.editableAddress,
            let host = CleanupSettings.server(at: cleanup.address(for: provider))?.host()
        {
            if cleanup.needsKey(for: provider) { return host }
            return provider == .other ? "On this Mac" : provider.name
        }
        return item.name
    }

    func label(_ choice: ProviderChoice) -> String {
        if case .fish("") = choice { return "Default voice" }
        if case .assistant(let selected) = choice,
            let name = catalogs[selected.connection]?.first(where: { $0.id == selected.modelID })?.name
        {
            return name
        }
        if case .api(let provider) = choice.item { return provider.model(choice.id)?.name ?? choice.id }
        return choice.id
    }

    func options(_ item: ProviderItem, for task: ProviderTask) -> [ProviderChoice] {
        var ids: [String] = []
        if case .api(let provider) = item { ids = provider.models.map(\.id) }
        switch task {
        case .assistant:
            return assistantOptions(item).map(ProviderChoice.assistant)
        case .cleanup:
            guard case .api(let provider) = item, canUse(provider) else { return [] }
            let saved = cleanup.model(for: provider)
            if !saved.isEmpty && !ids.contains(saved) && provider.api != .anthropicMessages {
                ids.insert(saved, at: 0)
            }
            return ids.map { .cleanup(provider, $0, cleanup.address(for: provider)) }
        case .voice:
            if item == .local { return LocalVoice.allCases.map(ProviderChoice.voice) }
            return item == .fish && hasKey(.fish) ? [.fish(assistant.fishVoice)] : []
        }
    }
}

/// The preview and the final confirmation use the same model and permissions as the next question.
struct SelectionReview: Equatable {
    let choice: ProviderChoice
    let title: String
    let message: String
    let revision: Int
    let credentials: Int

    @MainActor init(_ choice: ProviderChoice, model: AppModel) {
        self.choice = choice
        let settings = model.providers
        let assistant = model.assistant
        revision = assistant.selectionRevision
        credentials = settings.credentialRevision
        let name = settings.title(choice.item)
        title = "Use \(name) · \(settings.label(choice))?"
        var lines: [String] = []
        switch choice {
        case .assistant(let selected):
            if assistant.connection != selected.connection || model.assistantMayAct != model.actions(for: selected)
                || !assistant.isOn
            {
                lines.append(model.access(for: selected))
                switch selected.connection {
                case .openAI, .anthropic: lines.append("Usage is billed to this API key.")
                case .chatGPT: lines.append("Answers use this account’s plan or credits.")
                case .codex: lines.append("Codex uses the CLI’s ChatGPT plan or credits and its global instructions.")
                case .claudeCode: lines.append("Claude Code can use credits even with a subscription.")
                case .antigravity: lines.append("Antigravity can save chats even when Morse history is off.")
                case .local: break
                }
                if !assistant.isOn {
                    lines += model.activationNotes
                } else {
                    lines.append("This ends the current conversation.")
                }
            }
        case .cleanup(let provider, _, let address):
            if !model.cleanup.enabled || model.cleanup.provider != provider || model.cleanup.address != address {
                if settings.cleanup.needsKey(for: provider) {
                    lines.append("Dictations that need cleanup will go to \(name) using your saved key.")
                } else {
                    lines.append("Cleanup will run on this Mac.")
                }
                if let note = provider.note { lines.append(note) }
            }
        case .fish:
            if assistant.voice != .fishAudio {
                lines.append("Answer text goes to Fish Audio using your saved key. Your voice and screen stay here.")
            }
        case .off, .voice: break
        }
        message = lines.joined(separator: "\n\n")
    }
}

extension AppModel {
    var activationNotes: [String] {
        var notes: [String] = []
        let keys = Set([askKeys.holdKey?.label, askKeys.tapKey?.label].compactMap { $0 })
        if !keys.isEmpty { notes.append("Morse will listen for \(keys.sorted().joined(separator: " and ")).") }
        if wakeTesting && wakeWord { notes.append("Wake listening will resume and keep the microphone open.") }
        return notes
    }

    func actions(for choice: ModelSelection) -> Bool {
        ActionGate.allows(
            cloud: choice.connection == .openAI || choice.connection == .anthropic,
            model: choice.modelID, switchOn: AppDefaults.shared.bool(forKey: ActionGate.switchKey))
    }

    func access(for choice: ModelSelection) -> String {
        if choice.connection == .claudeCode || choice.connection == .antigravity {
            return "Only your question and recent conversation go to this agent."
        }
        if case .local = choice.connection { return "Your question and window context stay on this Mac." }
        let window = assistant.seesPictures ? "window text and a window picture" : "window text"
        let actions = actions(for: choice) ? " Action tools are available." : ""
        return "Sends your question, recent conversation and \(window).\(actions)"
    }

    func apply(_ choice: ProviderChoice) -> Bool {
        switch choice {
        case .assistant(let selected): return providers.select(selected)
        case .cleanup(let provider, let id, let address):
            return providers.selectCleanup(provider, model: id, address: address)
        case .voice(let voice):
            assistant.voice = .mac
            if assistant.localVoice != voice {
                assistant.localVoice = voice
                if assistant.isOn { useAssistant() }
            }
        case .fish(let id):
            guard providers.hasKey(.fish) else { return false }
            assistant.fishVoice = id
            assistant.voice = .fishAudio
        case .off(.assistant): assistant.brain = .off
        case .off(.cleanup): cleanup.enabled = false
        case .off(.voice): return false
        }
        return true
    }
}
