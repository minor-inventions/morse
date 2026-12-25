import MorseContext

/// What a turn's steps did to the screen, in words for the planner: a step says only that input was
/// sent, and a model shown just the next picture often can't tell its step worked and does it again.
/// Compared on this Mac from two looks, in any app, with nothing about the task in it.
enum ScreenChange {
    /// Lines named on each side. More than that is another page, which the new picture shows.
    static let most = 8

    static func describe(from before: Sight, to after: Sight) -> String {
        if before.app != after.app {
            return "now in \(after.app ?? "an unknown app") instead of \(before.app ?? "an unknown app")"
        }
        // Text beside a control tells twins apart; once there's one left it has none, and is the same control.
        let twins = shared(before).intersection(shared(after))
        func bare(_ control: AppControl) -> String { name(control, twins, value: false) }
        func full(_ control: AppControl) -> String { name(control, twins) }
        let (old, new) = (lines(before, full), lines(after, full))
        guard !old.isEmpty, !new.isEmpty else { return "unknown: look at the picture" }
        let (appeared, went) = (missing(new, from: old), missing(old, from: new))
        let anotherView = !after.partial && went.count > 2 && went.count * 2 > old.count && !appeared.isEmpty
        // One that only changed its value has appeared as it is now: it isn't gone. In another view,
        // naming what the old one held would read as if the step had removed it, but a tab that went
        // did close.
        let tabs = { (sight: Sight) in sight.controls.filter { $0.role == "tab" } }
        let closed = missing(tabs(before).map(bare), from: tabs(after).map(bare))
        let others = missing(lines(before, bare), from: lines(after, bare)).filter { !closed.contains($0) }
        // Cut short, a look doesn't say what isn't there, or what's new since.
        let gone = after.partial ? [] : anotherView ? closed : closed + others
        var parts: [String] = []
        if !gone.isEmpty { parts.append("gone: " + list(gone)) }
        if let title = after.window, title != before.window {
            parts.append("the window is now \(PlannerPrompt.quoted(AppControls.clipped(title)))")
        }
        if !appeared.isEmpty {
            let how =
                before.partial
                ? "showing, some maybe from before: " : anotherView ? "another view opened, showing: " : "appeared: "
            parts.append(how + list(appeared))
        }
        guard parts.isEmpty else { return parts.joined(separator: "; ") }
        return before.partial || after.partial ? "unknown: look at the picture" : "no control or text changed"
    }

    private static func name(_ control: AppControl, _ twins: Set<String>, value: Bool = true) -> String {
        PlannerPrompt.name(control, value: value, beside: twins.contains(kind(control)))
    }

    private static func kind(_ control: AppControl) -> String { control.role + " " + (control.label ?? "") }

    /// The kinds of control a look has more than one of.
    private static func shared(_ sight: Sight) -> Set<String> {
        Set(Dictionary(grouping: sight.controls, by: kind).filter { $0.value.count > 1 }.keys)
    }

    /// Each control and piece of text as one line, without its number or place: both move on their own.
    private static func lines(_ sight: Sight, _ name: (AppControl) -> String) -> [String] {
        let controls = sight.controls.filter { !$0.secure && ($0.label != nil || $0.value != nil) }
        let labels = Set(controls.compactMap(\.label))
        return controls.map(name)
            + sight.words.map(\.text).filter { !labels.contains($0) }.map(PlannerPrompt.quoted)
    }

    /// `lines` that `other` doesn't have, counting repeats, in their own order.
    private static func missing(_ lines: [String], from other: [String]) -> [String] {
        var left = Dictionary(other.map { ($0, 1) }, uniquingKeysWith: +)
        return lines.filter { line in
            guard let count = left[line], count > 0 else { return true }
            left[line] = count - 1
            return false
        }
    }

    private static func list(_ lines: [String]) -> String {
        let more = lines.count - most
        return lines.prefix(most).joined(separator: ", ") + (more > 0 ? " and \(more) more" : "")
    }
}

extension AgentRun {
    /// Steps and results the planner is reminded of.
    static let remembered = 30
}

extension AgentRun.State {
    struct Memo {
        /// The first look was taken.
        var looked = false
        /// The last reply only told the user something.
        var talked = false
        /// Where the user was when they asked.
        var asked: String?
    }

    /// The steps for the next turn, under where the user was when they asked: once "close this tab" has
    /// run, another tab is in front, and "this" read against it would close that one too.
    mutating func reminded(on sight: Sight) -> [String] {
        defer { memo.looked = true }
        if !memo.looked, let app = sight.app, let window = sight.window, !window.isEmpty {
            memo.asked = "\(app), window \(PlannerPrompt.quoted(AppControls.clipped(window)))"
        }
        guard run.executor.reachesBehind, !steps.isEmpty, let asked = memo.asked else { return steps }
        return [
            "(asked in \(asked): \"this\", \"here\" and \"next\" in the task mean from there, not from what shows now)"
        ]
            + steps
    }

    /// After a turn's steps ran and the screen settled: what they changed, for the next turn.
    mutating func compare(_ before: Sight, _ after: Sight) {
        guard run.executor.isLive, run.executor.reachesBehind else { return }
        keep("  result: " + ScreenChange.describe(from: before, to: after))
    }

    /// A reply that only told the user something changed nothing, so the next look shows the same
    /// screen. Asked once whether more is left; a second such reply is the ending, said already.
    mutating func onlyTalks(_ tally: ReplyTally) -> Bool {
        guard tally.onlySpoke else {
            memo.talked = false
            return false
        }
        guard !memo.talked else { return true }
        memo.talked = true
        keep("  (you told the user that and did nothing else: write done if that's the end, or do the next step)")
        return false
    }

    mutating func keep(_ step: String) {
        steps.append(step)
        if steps.count > AgentRun.remembered { steps.removeFirst(steps.count - AgentRun.remembered) }
    }
}
