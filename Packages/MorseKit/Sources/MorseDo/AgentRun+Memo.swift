import MorseContext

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
        noteAsked(on: sight)
        guard run.executor.reachesBehind, !steps.isEmpty, let asked = memo.asked else { return steps }
        return [
            "(asked in \(asked): \"this\", \"here\" and \"next\" in the task mean from there, not from what shows now)"
        ]
            + steps
    }

    /// Keeps where the user was at the first look.
    mutating func noteAsked(on sight: Sight) {
        defer { memo.looked = true }
        if !memo.looked, let app = sight.app, let window = sight.window, !window.isEmpty {
            memo.asked = "\(app), window \(PlannerPrompt.quoted(AppControls.clipped(window)))"
        }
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
