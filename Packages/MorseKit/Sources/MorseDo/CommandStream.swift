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

    public init() {}

    /// The lines `text` completes.
    public mutating func feed(_ text: String) -> [PlannedLine] {
        guard !isDone else { return [] }
        pending += text
        var lines: [PlannedLine] = []
        while !isDone, let newline = pending.firstIndex(where: \.isNewline) {
            let line = String(pending[..<newline])
            pending = String(pending[pending.index(after: newline)...])
            if let read = read(line) { lines.append(read) }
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
        guard !line.isEmpty, !line.hasPrefix("```") else { return nil }
        do {
            let command = try AgentCommand.parse(line)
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
