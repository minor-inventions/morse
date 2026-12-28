import Foundation

/// A one-shot wakeup. Finishing before the worker reaches the boundary is safe.
final class RunPause: Sendable {
    private let signal = AsyncStream<Void>.makeStream()

    func resume() { signal.continuation.finish() }

    func wait() async throws {
        for await _ in signal.stream {}
        try Task.checkCancellation()
    }
}

/// Freeze the kinds of input already dispatched at each interruption. Group aliases
/// together because even a different control number or keystroke can repeat a click.
struct ResumeGuard {
    private enum Input: Hashable {
        case focus, edit, activate, open, calendar, volume

        init?(_ command: AgentCommand) {
            switch command {
            case .focus: self = .focus
            case .type, .typeInto: self = .edit
            case .open: self = .open
            case .calendar: self = .calendar
            case .volume: self = .volume
            case .wait, .say, .ask, .done, .show: return nil
            default: self = .activate
            }
        }
    }

    private var ran = Set<Input>()
    private var blocked = Set<Input>()
    private var uncertain = false
    private var target: CuaWindowRef?
    private var title: String?
    private var app: String?

    mutating func observed(_ sight: Sight) {
        target = sight.resumeWindow
        title = sight.window
        app = sight.app
    }

    mutating func record(_ command: AgentCommand, uncertain: Bool = false) {
        if let input = Input(command) { ran.insert(input) }
        self.uncertain = self.uncertain || uncertain
    }

    mutating func resume(on sight: Sight) -> Bool {
        guard !uncertain, let target, !target.isPrivate, target == sight.resumeWindow,
            target.pid == sight.pid, app != nil, app == sight.app, title == sight.window
        else { return false }
        blocked = ran
        return true
    }

    func repeats(_ command: AgentCommand) -> Bool {
        guard let input = Input(command) else { return false }
        return blocked.contains(input)
    }
}
