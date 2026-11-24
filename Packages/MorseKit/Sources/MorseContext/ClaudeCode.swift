import Foundation
import MorseCore

/// Finds the project Claude Code is working on in the terminal in front, from
/// the process tree alone: no Accessibility, no reading the screen.
public struct ClaudeCodeFinder: Sendable {
    let table: any ProcessTable

    public init(table: any ProcessTable) {
        self.table = table
    }

    /// Helper processes a terminal's shells run under when those aren't
    /// children of the app itself, by bundle ID. Which apps are terminals is `Place`'s call.
    static let helpers: [String: [String]] = ["com.googlecode.iterm2": ["iTermServer"]]

    public static func isTerminal(_ app: FrontApp) -> Bool {
        Place(app) == .terminal
    }

    /// The working folder of the `claude` process running in `app`, if `app`
    /// is a terminal. A terminal can have several tabs running Claude Code,
    /// and which tab is showing can't be told from processes; the one started
    /// most recently is taken, as the likeliest one being used.
    public func projectFolder(for app: FrontApp) -> URL? {
        guard Self.isTerminal(app), let pid = app.pid else { return nil }
        let helpers = app.bundleID.flatMap { Self.helpers[$0] } ?? []
        let processes = table.all()
        var children: [Int32: [RunningProcess]] = [:]
        for process in processes { children[process.parent, default: []].append(process) }

        var roots = [pid]
        roots += processes.filter { process in helpers.contains { process.name.hasPrefix($0) } }.map(\.pid)
        var found: [RunningProcess] = []
        var queue = roots.map { ($0, 0) }
        var visited = Set(roots)
        while let (parent, depth) = queue.popLast() {
            guard depth < 16 else { continue }
            for child in children[parent] ?? [] where visited.insert(child.pid).inserted {
                if isClaude(child) { found.append(child) } else { queue.append((child.pid, depth + 1)) }
            }
        }
        for claude in found.sorted(by: { $0.started > $1.started }) {
            if let folder = table.workingDirectory(of: claude.pid) { return folder }
        }
        return nil
    }

    /// The native install runs as `…/claude/versions/<version>`; an npm install
    /// runs as node with Claude Code's `cli.js`.
    func isClaude(_ process: RunningProcess) -> Bool {
        if process.name == "claude" { return true }
        if let path = table.executable(of: process.pid) {
            if (path as NSString).lastPathComponent == "claude" || path.contains("/claude/versions/") { return true }
        }
        let arguments = table.arguments(of: process.pid).prefix(3)
        return arguments.contains { argument in
            (argument as NSString).lastPathComponent == "claude" || argument.hasSuffix("claude-code/cli.js")
                || argument.hasSuffix("claude-code/cli.mjs")
        }
    }
}
