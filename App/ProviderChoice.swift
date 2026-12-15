import MorseAgent
import MorseCore
import MorseModels
import MorseSpeech
import SwiftUI

/// The preview and the final confirmation use the same model and permissions as the next question.
struct SelectionReview: Equatable {
    let choice: ProviderChoice
    let previous: ProviderChoice
    let title: String
    let message: String
    let revision: Int
    let credentials: Int

    @MainActor init(_ choice: ProviderChoice, model: AppModel) {
        self.choice = choice
        previous = model.current(choice.task)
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
                case .local, .onDevice: break
                }
                if !assistant.isOn {
                    lines += model.activationNotes
                } else {
                    lines.append("This ends the current conversation.")
                }
            } else if assistant.selection != selected {
                lines.append("Changing the model ends the current conversation.")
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
        case .planCleanup:
            lines.append(
                "Only text that needs cleanup goes to OpenAI. Audio stays on this Mac. Cleanup uses this ChatGPT plan or credits and stays out of your conversations."
            )
        case .localCleanup, .speech: break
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
        if choice.connection == .onDevice {
            return "Your questions and recent conversation stay on this Mac. The model cannot see your screen."
        }
        if case .local = choice.connection { return "Your question and window context stay on this Mac." }
        let window = assistant.seesPictures ? "window text and a window picture" : "window text. Pictures stay off"
        let actions = actions(for: choice) ? " Action tools are available." : ""
        return "Sends your question, recent conversation and \(window).\(actions)"
    }

    func current(_ task: ProviderTask) -> ProviderChoice {
        providers.current(task, speech: speechModels.chosen)
    }

    func apply(_ choice: ProviderChoice) -> Bool {
        switch choice {
        case .speech(let speech):
            Task { await speechModels.choose(speech) }
        case .assistant(let selected): return providers.select(selected)
        case .localCleanup(let local):
            guard providers.selectLocalCleanup(local) else { return false }
            Task { await cleanup.prewarmLocal() }
        case .planCleanup(let id, let model): return providers.selectPlanCleanup(id, model: model)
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
        case .off(.voice), .off(.speech): return false
        }
        return true
    }
}
