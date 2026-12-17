import Foundation

/// A step as the user reads it in the pill: never coordinates, and only as much of what's
/// typed as fits.
public enum StepWords {
    /// The step a countdown let through: kept in sight in the chat after the run.
    public static func goingAhead(_ target: String) -> String { "Going ahead: \(target)" }
    public static func isGoingAhead(_ step: String) -> Bool { step.hasPrefix("Going ahead: ") }

    public static func describe(_ command: AgentCommand, _ observation: Sight?) -> String {
        switch command {
        case .open(.web(let url)): "Opening \(url.host ?? "the page")"
        case .open(.mail): "Starting an email"
        case .open(.app(let name)): "Opening \(name)"
        case .click, .double: "Clicking"
        case .move: "Pointing"
        case .drag: "Dragging"
        case .scroll: "Scrolling"
        case .type(let text), .typeInto(_, let text): "Typing “\(short(text))”"
        case .press(let chord): "Pressing \(chord.written)"
        case .pressControl(let number):
            observation?.control(number)?.label.map { "Pressing “\(short($0))”" } ?? "Pressing a button"
        case .focus: "Choosing a field"
        case .wait: "Waiting for the screen"
        case .say(let text), .ask(let text, _): text
        case .show(let mark): mark.described(observation)
        case .done: "Done"
        }
    }

    static func short(_ text: String) -> String {
        let line = text.replacingOccurrences(of: "\n", with: " ")
        return line.count <= 32 ? line : String(line.prefix(31)) + "…"
    }
}
