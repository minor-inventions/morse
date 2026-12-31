import MorseModels
import MorseSpeech
import SwiftUI

/// Detail navigation belongs to the main window. Re-entering Settings, including via
/// ⌘, from a detail page, clears any unconfirmed draft.
@MainActor @Observable
final class SettingsNavigation {
    enum Screen: Equatable {
        case dictation, accounts, task(ProviderTask), shortcuts, updates, local, search, agents, position, meetings
        case add(ProviderTask?), connection(ProviderItem)
        case editor(ProviderTask, ProviderItem, draft: ProviderChoice? = nil)
        case defaults(ProviderItem), review(ProviderChoice)

        var title: String {
            switch self {
            case .dictation: "Dictation"
            case .accounts: "Accounts & API keys"
            case .task(.speech): "Speech recognition"
            case .task(.cleanup): "Automatic polishing"
            case .task(.summaries): "Meeting summaries"
            case .task(.polish): "Polish with Claude"
            case .shortcuts: "Shortcuts"
            case .updates: "Updates"
            case .local: "Local models"
            case .search: "Search this Mac"
            case .agents: "Coding agents"
            case .position: "Morse position"
            case .meetings: "Meetings"
            case .add: "Other providers"
            case .connection(let item), .editor(_, let item, _): item.name
            case .defaults(.onDevice): "Use local defaults?"
            case .defaults(let item): "Use \(item.name) for…"
            case .review(let choice): "Use \(choice.item?.name ?? "this model") for \(choice.task.rawValue)?"
            }
        }
    }

    private(set) var stack: [Screen] = []
    private(set) var visit = 0
    var screen: Screen? { stack.last }
    func presentSetup() {
        presentingSetup = true
        restoreSetupFocus = true
    }

    var presentingSetup = false
    var restoreSetupFocus = false
    private var origin: MainView.Page?
    var previous: String { stack.dropLast().last?.title ?? origin?.title ?? "Settings" }

    private var taskIndex: Int? {
        stack.lastIndex {
            if case .task = $0 { return true }
            return false
        }
    }

    var startedFromTask: Bool { taskIndex != nil }

    func show(_ section: SettingsView.Section? = nil, returningTo page: MainView.Page? = nil) {
        presentingSetup = false
        restoreSetupFocus = false
        origin = page
        stack = section?.screen.map { [$0] } ?? []
        visit += 1
    }

    func push(_ screen: Screen) {
        // The two pages link to each other. Return to the caller instead of growing the stack.
        if (screen == .local || screen == .search), stack.dropLast().last == screen { return back() }
        // Back from review should restore the model ID the user typed. Keep this
        // only on the editor's navigation entry, never in saved settings.
        if case .review(let draft) = screen, case .editor(let task, let item, _) = stack.last {
            stack[stack.count - 1] = .editor(task, item, draft: draft)
        }
        stack.append(screen)
        visit += 1
    }

    func back() {
        guard !stack.isEmpty else { return }
        if stack.count == 1 { return exitDetail() }
        stack.removeLast()
        visit += 1
    }

    /// Save dismisses the picker and any editors, preserving the feature that launched it.
    func finish() {
        if let index = stack.lastIndex(where: { screen in
            switch screen {
            case .dictation, .meetings, .accounts, .local, .connection: true
            default: false
            }
        }) {
            stack = Array(stack.prefix(through: index))
            visit += 1
        } else {
            exitDetail()
        }
    }

    private func exitDetail() {
        if let origin { AppDefaults.shared.set(origin.rawValue, forKey: MainWindow.pageKey) }
        show()
    }

    /// Return to the originating job after setup. Browsing Providers stays on
    /// that connection, including when a new account acquires its permanent ID.
    /// `reviewing` first shows what the new account could do. Nothing changes until it's confirmed.
    func connected(_ item: ProviderItem, reviewing: Bool) {
        if let index = taskIndex {
            stack = Array(stack.prefix(through: index))
        } else if case .defaults = screen {
            stack = []
        } else {
            stack = (stack.first == .accounts ? [.accounts] : []) + [.connection(item)]
        }
        if reviewing || stack.isEmpty { stack.append(.defaults(item)) }
        visit += 1
    }
}

extension SettingsView {
    /// Stable names for pill recovery actions and the synthetic snapshot driver.
    enum Section: String, CaseIterable {
        case providers, dictation, accounts, speech, cleanup, local, search, shortcuts, updates, agents, meetings,
            summaries, position

        var screen: SettingsNavigation.Screen? {
            switch self {
            case .providers: nil
            case .dictation: .dictation
            case .accounts: .accounts
            case .speech: .task(.speech)
            case .cleanup: .task(.cleanup)
            case .local: .local
            case .search: .search
            case .shortcuts: .shortcuts
            case .updates: .updates
            case .agents: .agents
            case .position: .position
            case .meetings: .meetings
            case .summaries: .task(.summaries)
            }
        }
    }
}
