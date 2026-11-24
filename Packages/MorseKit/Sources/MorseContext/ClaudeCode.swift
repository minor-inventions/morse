import Foundation

/// Finds the project Claude Code is working on in the terminal in front, from
/// the process tree alone: no Accessibility, no reading the screen.
public struct ClaudeCodeFinder: Sendable {
    let table: any ProcessTable

    public init(table: any ProcessTable) {
        self.table = table
    }

    /// Terminals by bundle ID, with the names of helper processes their shells
    /// run under when those aren't children of the app itself.
    static let terminals: [String: [String]] = [
        "com.apple.Terminal": [],
        "com.mitchellh.ghostty": [],
        "com.googlecode.iterm2": ["iTermServer"],
        "dev.warp.Warp-Stable": [],
        "dev.warp.Warp-Preview": [],
    ]

    public static func isTerminal(_ app: FrontApp) -> Bool {
        app.bundleID.map { terminals[$0] != nil } ?? false
    }

    /// The working folder of the `claude` process running in `app`, if `app`
    /// is a terminal. A terminal can have several tabs running Claude Code,
    /// and which tab is showing can't be told from processes; the one started
    /// most recently is taken, as the likeliest one being used.
    public func projectFolder(for app: FrontApp) -> URL? {
        guard let bundleID = app.bundleID, let helpers = Self.terminals[bundleID], let pid = app.pid else {
            return nil
        }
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
