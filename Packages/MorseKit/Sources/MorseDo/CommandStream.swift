import Foundation

/// One complete line of the planner's reply, read.
public enum PlannedLine: Sendable, Equatable {
    case command(AgentCommand, line: String)
    case unreadable(line: String, LineError)
}

/// Splits the planner's streamed reply into lines and reads each one the moment its newline
/// arrives, so the first command can run while the model is still writing the second.
///
/// Text after the last newline waits: `finish()` reads it only once the provider said the
/// reply ended. A reply cut off mid-line never runs its last, half-written line.
/// Blank lines and Markdown code fences are skipped; `done` and `ask` end the reply, and
/// whatever follows them is ignored.
public struct CommandStream: Sendable {
    private var pending = ""
    public private(set) var isDone = false

    // Some planners put literal newlines inside the final quoted answer. From that
    // point on, buffer only for EOF. Never parse the body as new computer commands.
    private var collectingAnswer = false
    private let richAnswer: Bool
    public init(richAnswer: Bool = false) { self.richAnswer = richAnswer }

    /// The lines `text` completes.
    public mutating func feed(_ text: String) -> [PlannedLine] {
        guard !isDone else { return [] }
        pending += text
        guard !collectingAnswer else { return [] }
        var lines: [PlannedLine] = []
        while !isDone, let newline = pending.firstIndex(where: \.isNewline) {
            let line = String(pending[..<newline])
            pending = String(pending[pending.index(after: newline)...])
            if let read = read(line) {
                if case .unreadable = read, richAnswer,
                    line.split(whereSeparator: \.isWhitespace).first?.lowercased() == "done"
                {
                    collectingAnswer = true
                    pending = line + "\n" + pending
                    break
                }
                lines.append(read)
            }
        }
        if isDone { pending = "" }
        return lines
    }

    /// The last line, when the reply ended without a newline after it. Call only when the
    /// provider said the reply is complete.
    public mutating func finish() -> [PlannedLine] {
        defer { pending = "" }
        guard !isDone, let read = read(pending) else { return [] }
        return [read]
    }

    private mutating func read(_ raw: String) -> PlannedLine? {
        let line = raw.trimmingCharacters(in: .whitespaces)
        guard !line.isEmpty else { return nil }
        if line.hasPrefix("```") {
            // A raw chat example must never become computer input.
            if richAnswer { isDone = true }
            return nil
        }
        do {
            let command = try AgentCommand.parse(line, richAnswer: richAnswer)
            // `done` and `ask` end the reply: nothing after them is read.
            switch command {
            case .done, .ask: isDone = true
            default: break
            }
            return .command(command, line: line)
        } catch {
            return .unreadable(line: line, error)
        }
    }
}

/// One reply's lines so far.
struct ReplyTally {
    var navigation: NavigationHistory.Step?
    var lines = 0
    var commands = 0
    /// Commands that ran.
    var performed = 0
    /// UTF-8 bytes received.
    var text = 0
    /// Why a `done` can't be believed without a look: a line before it couldn't be read,
    /// or a wait came before it (so the planner meant to see the result).
    var doubt: String?
    /// Why a step that acts can't run on the picture it was planned from: a live `open`
    /// changed the screen and the app in front, or a step before it couldn't be read (it may
    /// have been the click that puts focus where the typing goes).
    var stale: String?

    /// Why `command` must wait for a new look, or nil when it can run now.
    func held(_ command: AgentCommand) -> String? {
        if command.looks { return stale ?? repeats(command) }
        if command.does, let again = repeats(command) { return again }
        if case .done = command { return doubt ?? unverified }
        if case .say = command { return unverified }
        if case .ask = command { return doubt }
        return nil
    }

    /// A later verified field edit cannot prove an earlier selection took effect.
    private var unverified: String?

    mutating func ran(_ command: AgentCommand, by executor: any CommandExecutor, on sight: Sight) {
        ran(command, live: executor.isLive, on: sight)
        guard executor.isLive, executor.reachesBehind, command.acts,
            !executor.verifies(command, on: sight)
        else { return }
        unverified = "check the result on the new screen before claiming success"
    }

    /// What this reply has already pressed. A second press of the same thing waits for a look: most
    /// are the model saying its step twice, and the ones that aren't cost one more look.
    private var pressed: Set<AgentCommand.Pressed> = []
    /// Steps this reply ran, how often each. After a line that's no command, the model is often off its
    /// track and writes its steps over again, even the ones that may be meant several times: a scroll.
    private var steps: [(command: AgentCommand, times: Int)] = []
    var strayed = false
    /// The most times one reply runs the same step without a look.
    static let mostRepeats = 10

    private func repeats(_ command: AgentCommand) -> String? {
        if command.pressed.map(pressed.contains) == true { return "you already pressed that in this reply" }
        let times = steps.first { $0.command == command }?.times ?? 0
        return times >= (strayed ? 1 : Self.mostRepeats) ? "you already did that in this reply" : nil
    }

    /// The reply told the user something and did nothing else.
    var onlySpoke: Bool { commands > 0 && spoke == lines }
    private var spoke = 0

    private var needsSettle = false { didSet { if needsSettle { changed = true } } }
    /// A step may have changed the screen, whether or not a `wait` has let it settle since.
    private(set) var changed = false

    func settleTarget(_ sight: Sight) -> Sight? {
        guard needsSettle else { return nil }
        var target = sight
        if leftWindow { target.settleWindow = nil }
        return target
    }

    /// Opening another app or acting outside the window needs the whole display to settle.
    private var leftWindow = false

    /// What a step that ran says about the lines after it.
    mutating func ran(_ command: AgentCommand, live: Bool, on sight: Sight) {
        if live && command.acts { needsSettle = true }
        if live, let target = command.pressed { pressed.insert(target) }
        if live, command.does {
            if let index = steps.firstIndex(where: { $0.command == command }) {
                steps[index].times += 1
            } else {
                steps.append((command, 1))
            }
        }
        if case .say = command { spoke += 1 }
        switch command {
        case .wait:
            // Any pending settle ran during this pause. A later action starts a new one.
            needsSettle = false
            doubt = doubt ?? "it came after a wait"
        case .calendar(.show) where live:
            // Calendar comes forward with the event.
            needsSettle = true
            stale = "Calendar opened"
            leftWindow = true
        case .calendar(.find):
            // Its events reach the planner only in the next turn.
            doubt = doubt ?? "it came before the calendar's events were read"
        case .open(.gmail(.draft)) where live:
            // Gmail may show its sign-in page instead: the draft is ready only once it's seen.
            needsSettle = true
            stale = "open changed the screen"
            leftWindow = true
            doubt = doubt ?? "the Gmail draft hasn't been seen yet"
        case .open where live:
            needsSettle = true
            stale = "open changed the screen"
            leftWindow = true
        case .click(let p, _, _), .double(let p), .drag(let p, _), .scroll(let p, _, _):
            if let window = sight.settleWindow, let point = sight.geometry?.point(p),
                !window.bounds.contains(point)
            {
                leftWindow = true
            }
        default: break
        }
    }
}
