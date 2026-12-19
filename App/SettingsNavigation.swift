import MorseModels
import MorseSpeech
import SwiftUI

/// Detail navigation belongs to the main window. Re-entering Settings, including via
/// ⌘, from a detail page, clears any unconfirmed draft.
@MainActor @Observable
final class SettingsNavigation {
    enum Screen: Equatable {
        case task(ProviderTask), shortcuts, updates, local, search
        case add(ProviderTask?), connection(ProviderItem)
        case editor(ProviderTask, ProviderItem, draft: ProviderChoice? = nil)
        case defaults(ProviderItem), review(ProviderChoice)

        var title: String {
            switch self {
            case .task(let task): task.rawValue
            case .shortcuts: "Shortcuts"
            case .updates: "Updates"
            case .local: "Local models"
            case .search: "Search this Mac"
            case .add: "Other providers"
            case .connection(let item), .editor(_, let item, _): item.name
            case .defaults(let item): "Use \(item.name) defaults?"
            case .review(let choice): "Use \(choice.item?.name ?? "this model") for \(choice.task.rawValue)?"
            }
        }
    }

    private(set) var stack: [Screen] = []
    private(set) var visit = 0
    var screen: Screen? { stack.last }
    private var origin: MainView.Page?
    var previous: String { stack.dropLast().last?.title ?? origin?.title ?? "Settings" }

    var startedFromTask: Bool {
        if case .task = stack.first { return true }
        return false
    }

    func show(_ section: SettingsView.Section? = nil, returningTo page: MainView.Page? = nil) {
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
        if stack.count == 1 { return finish() }
        stack.removeLast()
        visit += 1
    }

    /// Back and a confirmed choice both return to the page that opened setup.
    func finish() {
        if let origin { AppDefaults.shared.set(origin.rawValue, forKey: MainWindow.pageKey) }
        show()
    }

    /// Return to the originating job after setup. Browsing Providers stays on
    /// that connection, including when a new account acquires its permanent ID.
    func connected(_ item: ProviderItem) {
        if let index = stack.lastIndex(where: {
            if case .task = $0 { return true }
            return false
        }) {
            stack = Array(stack.prefix(through: index))
        } else if case .defaults = screen {
            stack = [.defaults(item)]
        } else {
            stack = [.connection(item)]
        }
        visit += 1
    }
}

extension SettingsView {
    /// Stable names for pill recovery actions and the synthetic snapshot driver.
    enum Section: String, CaseIterable {
        case providers, speech, cleanup, assistant, voice, local, shortcuts, updates

        var screen: SettingsNavigation.Screen? {
            switch self {
            case .providers: nil
            case .speech: .task(.speech)
            case .cleanup: .task(.cleanup)
            case .assistant: .task(.assistant)
            case .voice: .task(.voice)
            case .local: .local
            case .shortcuts: .shortcuts
            case .updates: .updates
            }
        }
    }
}
