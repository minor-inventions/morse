import Foundation
import MorseContext
import MorseCore

/// The Claude desktop app's Code tab runs each session as a `claude` process under the app,
/// working in the session's folder: the project, or a worktree of it. Which window shows
/// which session can't be told from processes, so the sessions are ranked by how recently
/// each one did work, and the top repositories' names are used.
extension ClaudeCodeFinder {
    static let claudeApps: Set<String> = ["com.anthropic.claudefordesktop"]

    public static func isClaudeApp(_ app: FrontApp) -> Bool {
        app.bundleID.map(claudeApps.contains) ?? false
    }

    /// The Claude Code sessions running under the Claude app, if `app` is it.
    public func sessions(in app: FrontApp) -> [RunningProcess] {
        guard Self.isClaudeApp(app) else { return [] }
        return search(app).claudes
    }
}

/// When each Claude Code session last did work, from its CPU time between lookups. Kept in
/// memory: process IDs and numbers, never a folder or a name.
public actor SessionActivity {
    private struct Key: Hashable {
        let pid: Int32
        let started: Date
    }
    private var last: [Key: (cpu: UInt64, active: Date)] = [:]

    public init() {}

    /// `sessions`, the most recently active first. A session that used CPU since the last
    /// lookup was active now; one seen for the first time counts from when it started; ties
    /// go to the one that did more, then the newest.
    func rank(_ sessions: [(process: RunningProcess, cpu: UInt64?)], now: Date) -> [RunningProcess] {
        var next: [Key: (cpu: UInt64, active: Date)] = [:]
        var grew: [Key: UInt64] = [:]
        for (process, cpu) in sessions {
            let key = Key(pid: process.pid, started: process.started)
            let cpu = cpu ?? 0
            var active = process.started
            if let prior = last[key] {
                active = prior.active
                if cpu > prior.cpu {
                    active = now
                    grew[key] = cpu - prior.cpu
                }
            }
            next[key] = (cpu, active)
        }
        last = next
        func key(_ process: RunningProcess) -> Key { Key(pid: process.pid, started: process.started) }
        return sessions.map(\.process).sorted { a, b in
            let (x, y) = (next[key(a)]!.active, next[key(b)]!.active)
            if x != y { return x > y }
            let (gx, gy) = (grew[key(a)] ?? 0, grew[key(b)] ?? 0)
            if gx != gy { return gx > gy }
            return a.started > b.started
        }
    }
}

extension ProjectLookup {
    /// Repositories whose names are used at once in the Claude app. Two covers a project and
    /// a second one open beside it without letting every old session's names in.
    static let mostRepositories = 2

    /// The folders to scan for the Claude app: one per repository (a worktree counts as its
    /// repository), the most recently active session's first, at most `mostRepositories`.
    /// Each passes the same checks as a terminal's shell folder.
    func claudeAppFolders(_ app: FrontApp, now: Date = .now) async -> [URL] {
        let sessions = finder.sessions(in: app)
        guard !sessions.isEmpty else { return [] }
        let samples = sessions.map { (process: $0, cpu: finder.table.cpuTime(of: $0.pid)) }
        var repositories = Set<String>()
        var folders: [URL] = []
        for session in await activity.rank(samples, now: now) {
            guard let folder = finder.table.workingDirectory(of: session.pid), isScannable(folder),
                repositories.insert(repository(folder).standardizedFileURL.path).inserted
            else { continue }
            folders.append(folder)
            if folders.count == Self.mostRepositories { break }
        }
        return folders
    }
}

extension ProjectScanner {
    /// The repository a checkout belongs to: for a worktree, the one its `.git` file points
    /// into ("gitdir: ~/morse/.git/worktrees/x" → ~/morse); else the checkout itself.
    @Sendable public static func mainRepository(of folder: URL) -> URL {
        let root = projectRoot(containing: folder)
        let git = root.appendingPathComponent(".git")
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: git.path, isDirectory: &isFolder), !isFolder.boolValue,
            let text = try? String(contentsOf: git, encoding: .utf8),
            let line = text.split(separator: "\n").first, line.hasPrefix("gitdir: ")
        else { return root }
        let gitdir = line.dropFirst("gitdir: ".count).trimmingCharacters(in: .whitespaces)
        guard let marker = gitdir.range(of: "/.git/worktrees/") else { return root }
        return URL(fileURLWithPath: String(gitdir[..<marker.lowerBound]), isDirectory: true).standardizedFileURL
    }
}
