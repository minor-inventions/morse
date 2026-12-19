import MorseCore
import MorseDictation
import MorseModels
import MorseSpeech
import SwiftUI

/// The preview and the final confirmation use the same model and permissions as the next request.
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
            if assistant.connection != selected.connection || !assistant.isOn {
                if selected.connection == .claudeCLI {
                    lines.append(
                        "Claude Code sends this task’s text, corrections, steps, screenshots, app names and controls to its configured provider. Morse handles actions and permissions."
                    )
                    if assistant.liveEnabled {
                        lines.append("Live Mode will pause. Hold the Assistant shortcut for one request.")
                    }
                    lines.append("After restarting Morse Dev, load models and confirm your choice again.")
                } else {
                    lines.append(AppModel.doItAccess)
                    if !assistant.supportsLive && assistant.liveRequested {
                        lines.append(
                            "Your saved Live Mode setting will return. Pressing the shortcut starts mic and screen sharing."
                        )
                    }
                }
                switch selected.connection {
                case .api(let provider):
                    lines.append("Usage is billed to this API key.")
                    if let note = provider.note { lines.append(note) }
                case .claudeCLI:
                    if let method = settings.claudeSignInMethod {
                        lines.append("Claude Code sign-in · \(method)")
                    }
                case .chatGPT: lines.append("Requests use this account’s plan or credits.")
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
        case .planCleanup:
            lines.append(
                "Only text that needs cleanup goes to OpenAI. Audio stays on this Mac. Cleanup uses this ChatGPT plan or credits and stays out of your conversations."
            )
        case .localCleanup, .speech, .off, .voice: break
        }
        message = lines.joined(separator: "\n\n")
    }
}

extension AppModel {
    /// What Do it sends to the assistant's model, for the review before it's used.
    static let doItAccess =
        "While a request runs, sends what you asked, a picture of the screen and the app’s controls."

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
            if assistant.localVoice != voice {
                assistant.localVoice = voice
                loadVoice()
            }
        case .off(.assistant): assistant.pause()
        case .off(.cleanup): cleanup.enabled = false
        case .off(.voice), .off(.speech): return false
        }
        return true
    }
}
