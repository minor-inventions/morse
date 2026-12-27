import Foundation
import MorseCore

/// The pill uses short previews. The chat can show a complete step.
public enum StepWords {
    /// The step a countdown let through: kept in sight in the chat after the run.
    private static let countdownPrefix = "Going ahead: "
    public static func goingAhead(_ target: String) -> String { countdownPrefix + target }
    public static func isGoingAhead(_ step: String) -> Bool { step.hasPrefix(countdownPrefix) }
    public static func countdownTarget(_ step: String) -> String? {
        guard isGoingAhead(step) else { return nil }
        return String(step.dropFirst(countdownPrefix.count))
    }

    public static func describe(_ command: AgentCommand, _ observation: Sight?, preview: Bool = true) -> String {
        switch command {
        case .open(.web(let url)): "Opening \(url.host ?? "the page")"
        case .open(.mail): "Starting an email"
        case .open(.gmail(.search)): "Searching Gmail"
        case .open(.gmail(.draft)): "Writing a Gmail draft"
        case .open(.app(let name)): "Opening \(name)"
        case .click, .double: "Clicking"
        case .move: "Pointing"
        case .drag: "Dragging"
        case .scroll: "Scrolling"
        case .type(let text), .typeInto(_, let text): "Typing “\(preview ? line(text, true) : text)”"
        case .press(let chord): "Pressing \(chord.written)"
        case .pressControl(let number):
            observation?.control(number)?.label.map { "Pressing “\(line($0, preview))”" } ?? "Pressing a button"
        case .focus: "Choosing a field"
        case .choose(_, let option): "Choosing “\(line(option, preview))”"
        case .wait: "Waiting for the screen"
        case .say(let text), .ask(let text, _): text
        case .show(let mark): mark.described(observation, preview: preview)
        case .done: "Done"
        case .calendar(.find): "Checking your calendar"
        case .calendar(.add(let title, _, _)): "Adding “\(line(title, preview))” to your calendar"
        case .calendar(.move): "Moving an event"
        case .calendar(.show): "Opening the event in Calendar"
        case .volume(.mute(true)): "Muting the sound"
        case .volume(.mute(false)): "Unmuting the sound"
        case .volume(.by(let change)): change < 0 ? "Turning the volume down" : "Turning the volume up"
        case .volume(.to(let level)): "Setting the volume to \(level)"
        }
    }

    static func line(_ text: String, _ preview: Bool) -> String {
        let line = text.replacingOccurrences(of: "\n", with: " ")
        return !preview || line.count <= 32 ? line : String(line.prefix(31)) + "…"
    }
}
