import Foundation
import MorseSearch

extension AgentRun {
    /// Choose at most one local command before the first planning turn. An inconclusive
    /// attempt can continue with the planner, never with a second interpretation of the words.
    private enum InitialCommand {
        case workflow(Workflow.Replay)
        case clarifyBrowser
        case browser(BrowserShortcut)
        case checkbox(String)
        case files(FileRequest, ShowFiles, appName: String?)
        case menu(MenuCommand)
        case undo(CalendarDesk)
        case open(QuickCommand)
        case observe
    }

    private var initialCommand: InitialCommand {
        if let workflow { return .workflow(workflow) }
        // "Open the find bar" also looks like an app name. A refusal is final.
        if quick, let shortcut = BrowserShortcut.parse(task) {
            guard task == said, !executor.answersOnly else { return .clarifyBrowser }
            return .browser(shortcut)
        }
        // Screen reviews disable action shortcuts, but can still answer a read-only question.
        if quick || executor.answersOnly, task == said,
            let match = task.wholeMatch(of: /(?i)is the ([a-z]+(?: [a-z]+){0,3}) checkbox checked\??/)
        {
            return .checkbox(String(match.1))
        }
        guard quick else { return .observe }
        if let showFiles, let request = FileRequest.parse(task) {
            // A bare “open PDF Expert” can also name an app. Never guess by similarity.
            if appSearch != nil, case .direct(.app(let name)) = QuickCommand.parse(task),
                request.text.caseInsensitiveCompare(name) == .orderedSame
            {
                return .files(request, showFiles, appName: name)
            }
            return .files(request, showFiles, appName: nil)
        }
        if !executor.answersOnly, let menu = MenuCommand.parse(task) { return .menu(menu) }
        if planner != nil, let calendar = executor.calendar, CalendarQuestion.undoPhrase(task) {
            return .undo(calendar)
        }
        if let command = QuickCommand.parse(task) { return .open(command) }
        return .observe
    }

    func start(_ state: inout State) async throws -> Ending? {
        switch initialCommand {
        case .workflow(let replay): return try await replay.perform(in: self)
        case .clarifyBrowser: return .asked("Please ask for a browser action on its own.", choices: [])
        case .browser(let shortcut): return try await state.navigate(shortcut)
        case .checkbox(let label): return try await state.checkboxAnswer(label)
        case .files(let request, let show, let appName):
            return try await state.searchFiles(request, show: show, appName: appName)
        case .menu(let menu): return try await state.pressMenu(menu)
        case .undo(let calendar): return try await calendarUndo(calendar).map { .done($0) }
        case .open(let command): return try await state.open(command, using: appSearch)
        case .observe: return nil
        }
    }
}
