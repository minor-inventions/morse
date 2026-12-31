import MorseCore
import MorseDictation
import MorseModels
import MorseShell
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
        revision = model.accounts.claudeRevision
        credentials = settings.credentialRevision
        let name = settings.title(choice.item)
        title = "Use \(name) · \(settings.label(choice))?"
        var lines: [String] = []
        switch choice {
        case .polish:
            if model.accounts.claudeModel.isEmpty {
                lines.append("Only a past dictation you choose to polish goes to Claude Code, when you ask.")
                lines.append(
                    settings.canRememberClaude
                        ? "Morse will check this connection on launch and resume only if it still matches."
                        : "Review this connection again after restarting Morse.")
                if let method = settings.claudeSignInMethod { lines.append("Claude Code sign-in · \(method)") }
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
                "From dictation, only text that needs cleanup goes to OpenAI. The audio stays on this Mac. Cleanup uses this ChatGPT plan or credits and stays out of your conversations."
            )
        case .summary(let summary):
            lines.append(settings.summaryConsent(summary))
        case .localCleanup, .speech, .off: break
        }
        message = lines.joined(separator: "\n\n")
    }
}

extension AppModel {
    func current(_ task: ProviderTask) -> ProviderChoice {
        providers.current(task, speech: speechModels.chosen)
    }

    func apply(_ choice: ProviderChoice) -> Bool {
        switch choice {
        case .speech(let speech):
            Task { await speechModels.choose(speech) }
        case .polish(let model): return providers.selectClaude(model)
        case .localCleanup(let local):
            guard providers.selectLocalCleanup(local) else { return false }
            Task { await cleanup.prewarmLocal() }
        case .planCleanup(let id, let model): return providers.selectPlanCleanup(id, model: model)
        case .cleanup(let provider, let id, let address):
            return providers.selectCleanup(provider, model: id, address: address)
        case .summary(let summary): return providers.selectSummary(summary)
        case .off(.polish): return providers.selectClaude("")
        case .off(.cleanup): cleanup.enabled = false
        case .off(.speech), .off(.summaries): return false
        }
        return true
    }
}
