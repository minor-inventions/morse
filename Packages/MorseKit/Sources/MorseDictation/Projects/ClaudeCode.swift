import Foundation
import MorseContext
import MorseSpeech

/// Finds the project the terminal in front is working in, from the process tree
/// alone: no Accessibility, no reading the screen. Claude Code's folder first, else
/// the folder a shell's prompt sits in. The Claude app's sessions: `ClaudeApp.swift`.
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
        guard Self.isTerminal(app) else { return nil }
        let (claudes, _) = search(app)
        for claude in claudes.sorted(by: { $0.started > $1.started }) {
            if let folder = table.workingDirectory(of: claude.pid) { return folder }
        }
        return nil
    }

    /// Shells people type in, by the kernel's name for them ("-zsh" for a login shell).
    /// Not `sh` or `dash`: those mostly run scripts (`just`, build steps) in other folders.
    static let shells: Set<String> = ["zsh", "bash", "fish", "nu", "tcsh", "ksh", "xonsh", "elvish"]

    /// The working folders of the shells running in `app`, if it's a terminal: the
    /// folder a plain prompt sits in ("~/morse $"), newest shell first. Which tab is
    /// showing can't be told from processes, so the newest is the likeliest one in use.
    public func shellFolders(for app: FrontApp) -> some Sequence<URL> {
        let (_, shells) = Self.isTerminal(app) ? search(app) : ([], [])
        return shells.sorted(by: { $0.started > $1.started }).lazy.compactMap { table.workingDirectory(of: $0.pid) }
    }

    /// The Claude Code processes and the shells under `app`, if it's a terminal or the Claude app.
    func search(_ app: FrontApp) -> (claudes: [RunningProcess], shells: [RunningProcess]) {
        guard Self.isTerminal(app) || Self.isClaudeApp(app), let pid = app.pid else { return ([], []) }
        let helpers = app.bundleID.flatMap { Self.helpers[$0] } ?? []
        let processes = table.all()
        var children: [Int32: [RunningProcess]] = [:]
        for process in processes { children[process.parent, default: []].append(process) }

        var roots = [pid]
        roots += processes.filter { process in helpers.contains { process.name.hasPrefix($0) } }.map(\.pid)
        var claudes: [RunningProcess] = []
        var shells: [RunningProcess] = []
        var queue = roots.map { ($0, 0) }
        var visited = Set(roots)
        while let (parent, depth) = queue.popLast() {
            guard depth < 16 else { continue }
            for child in children[parent] ?? [] where visited.insert(child.pid).inserted {
                if isClaude(child) {
                    claudes.append(child)
                    continue
                }
                if Self.shells.contains(String(child.name.drop(while: { $0 == "-" }))) { shells.append(child) }
                queue.append((child.pid, depth + 1))
            }
        }
        return (claudes, shells)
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
