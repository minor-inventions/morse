import Foundation
import MorseContext

/// Private to one run. Control numbers are only meaningful within a single look.
struct TypingHistory {
    private struct Window: Equatable {
        let app: String?
        let pid: Int32?
        let title: String?

        init(_ sight: Sight) {
            app = sight.app
            pid = sight.pid
            title = sight.window
        }
    }

    private struct Field: Equatable {
        let window: Window
        let role: String
        let label: String?
        let frame: CGRect

        init?(_ control: AppControl?, _ sight: Sight) {
            guard let control, !control.secure, control.label != nil || !control.frame.isEmpty,
                SafetyGate.textRoles.contains(AppControls.role(named: control.role))
            else { return nil }
            window = Window(sight)
            role = control.role
            label = control.label
            frame = control.frame
        }
    }

    private struct Write {
        let field: Field?
        let window: Window
        let text: String
        let turn: Int
    }

    private var writes: [Write] = []
    private var uncertain: Set<String> = []
    private var focus: Field?
    private var selectingAll: Window?
    private var extraCopy: String?

    mutating func request(_ words: String) {
        writes.removeAll()
        // Only a direct request for two copies of this payload authorizes a second write.
        let twice = /^\s*(?:please\s+)?(?:type|enter|write|paste)\s+(.+?)\s+twice[.!?]?\s*$/
        extraCopy = words.lowercased().wholeMatch(of: twice).map {
            String($0.1).trimmingCharacters(in: CharacterSet(charactersIn: "\"“”"))
        }
    }

    private func write(_ command: AgentCommand, on sight: Sight, turn: Int) -> Write? {
        let window = Window(sight)
        switch command {
        case .type(let text):
            let field = focus.flatMap { previous in
                sight.controls.contains { Field($0, sight) == previous } ? previous : nil
            }
            return Write(field: field, window: window, text: text, turn: turn)
        case .typeInto(let number, let text):
            let field = Field(sight.control(number), sight)
            return Write(field: field, window: window, text: text, turn: turn)
        default: return nil
        }
    }

    func question(_ command: AgentCommand, on sight: Sight, turn: Int) -> String? {
        guard let next = write(command, on: sight, turn: turn) else { return nil }
        if uncertain.contains(next.text) {
            return "Some text may already have landed. Can you check the field before continuing?"
        }
        if case .type = command, selectingAll == next.window { return nil }
        guard repeats(next), extraCopy != next.text.lowercased() else { return nil }
        return "I already typed that here. Should I type it again?"
    }

    private func repeats(_ next: Write) -> Bool {
        writes.contains {
            $0.turn != next.turn && $0.window == next.window && $0.field == next.field && $0.text == next.text
        }
    }

    mutating func refused(_ command: AgentCommand, on sight: Sight, turn: Int, refusal: StepRefusal) {
        guard refusal.inputPosted else { return }
        if !refusal.selectionOnly, let attempt = write(command, on: sight, turn: turn) {
            uncertain.insert(attempt.text)
        }
        focus = nil
        selectingAll = nil
    }

    mutating func ran(_ command: AgentCommand, on sight: Sight, turn: Int, effect: String) {
        if let next = write(command, on: sight, turn: turn) {
            if repeats(next) { extraCopy = nil }
            writes.removeAll { $0.field == next.field && $0.window == next.window }
            writes.append(next)
            // Setting the value through Accessibility needn't move focus.
            if case .typeInto = command, effect.hasPrefix("typed ") { focus = next.field }
            selectingAll = nil
            return
        }
        switch command {
        case .wait, .say, .show, .move, .volume: return
        case .press(KeyChord([.command], "a")):
            selectingAll = Window(sight)
            return
        case .focus(let number):
            focus = Field(sight.control(number), sight)
        case .click(let pixel, _, _):
            focus = sight.geometry?.point(pixel).flatMap { point in
                Field(sight.controls.first { $0.frame.contains(point) }, sight)
            }
        default:
            focus = nil
        }
        // Without an identified field, continuity ends as soon as focus may have moved.
        writes.removeAll { $0.field == nil }
        selectingAll = nil
    }
}
