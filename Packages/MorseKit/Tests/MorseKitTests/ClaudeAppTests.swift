import Foundation
import Synchronization
import Testing

@testable import MorseContext
@testable import MorseCore
@testable import MorseDictation

/// `FakeProcesses` with CPU times that can move between lookups.
private final class Busy: ProcessTable {
    let fake: FakeProcesses
    let cpu: Mutex<[Int32: UInt64]>

    init(_ fakes: [FakeProcesses.Fake], cpu: [Int32: UInt64] = [:]) {
        fake = FakeProcesses(fakes: fakes)
        self.cpu = Mutex(cpu)
    }

    func all() -> [RunningProcess] { fake.all() }
    func executable(of pid: Int32) -> String? { fake.executable(of: pid) }
    func arguments(of pid: Int32) -> [String] { fake.arguments(of: pid) }
    func workingDirectory(of pid: Int32) -> URL? { fake.workingDirectory(of: pid) }
    func cpuTime(of pid: Int32) -> UInt64? { cpu.withLock { $0[pid] } }
    func work(_ pid: Int32, _ amount: UInt64) { cpu.withLock { $0[pid, default: 0] += amount } }
}

private let home = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL.path
private let claudeApp = FrontApp(name: "Claude", bundleID: "com.anthropic.claudefordesktop", pid: 200)
private let codeBinary =
    "/Users/me/Library/Application Support/Claude/claude-code/2.1.335/claude.app/Contents/MacOS/claude"

/// A Code-tab session as the Claude app runs it: the app, a `disclaimer` helper, then `claude`.
private func session(_ pid: Int32, in folder: String, started: TimeInterval) -> [FakeProcesses.Fake] {
    [
        process(pid - 1, parent: 200, "disclaimer", started: started),
        process(pid, parent: pid - 1, "claude", started: started, executable: codeBinary, folder: home + "/" + folder),
    ]
}

/// Worktrees under "<repo>/.claude/worktrees/" belong to <repo>, as their `.git` files say.
@Sendable private func repository(_ folder: URL) -> URL {
    let path = folder.path
    guard let marker = path.range(of: "/.claude/worktrees/") else { return folder }
    return URL(fileURLWithPath: String(path[..<marker.lowerBound]))
}

private func lookup(_ table: any ProcessTable, activity: SessionActivity = SessionActivity()) -> ProjectLookup {
    ProjectLookup(table: table, isRepository: { _ in true }, repository: repository, activity: activity)
}

private func paths(_ folders: [URL]) -> [String] { folders.map { String($0.path.dropFirst(home.count + 1)) } }

@Suite struct ClaudeAppTests {
    @Test("The Claude app's Code sessions are found under it, through the helper they run in")
    func sessions() {
        let table = FakeProcesses(
            fakes: [process(200, parent: 1, "Claude")] + session(11, in: "morse", started: 10)
                + session(21, in: "savi-portfolio", started: 20))
        #expect(ClaudeCodeFinder(table: table).sessions(in: claudeApp).map(\.pid).sorted() == [11, 21])
        // Not a terminal: no shells, and no single "Claude Code's folder".
        #expect(ClaudeCodeFinder(table: table).projectFolder(for: claudeApp) == nil)
    }

    @Test("One folder per repository: worktrees of the same repo count once")
    func oneRepository() async {
        let table = Busy(
            [process(200, parent: 1, "Claude")]
                + session(11, in: "morse/.claude/worktrees/wake-word", started: 10)
                + session(21, in: "morse/.claude/worktrees/misheard", started: 20)
                + session(31, in: "morse", started: 30))
        #expect(paths(await lookup(table).claudeAppFolders(claudeApp)) == ["morse"])
    }

    @Test("Two repositories at most, the most recently active first")
    func mostActive() async {
        let table = Busy(
            [process(200, parent: 1, "Claude")]
                + session(11, in: "morse/.claude/worktrees/a", started: 10)
                + session(21, in: "savi-portfolio", started: 20)
                + session(31, in: "old-thing", started: 5))
        let lookup = lookup(table)
        // Nothing measured yet: the newest sessions first.
        #expect(paths(await lookup.claudeAppFolders(claudeApp)) == ["savi-portfolio", "morse/.claude/worktrees/a"])
        // Savi talks to the morse session: it used CPU since the last look, so it leads.
        table.work(11, 500)
        #expect(paths(await lookup.claudeAppFolders(claudeApp)) == ["morse/.claude/worktrees/a", "savi-portfolio"])
        // Then the old one wakes up; quiet since, morse stays second ahead of portfolio.
        table.work(31, 50)
        #expect(paths(await lookup.claudeAppFolders(claudeApp)) == ["old-thing", "morse/.claude/worktrees/a"])
    }

    @Test("When two sessions both worked since the last look, the one that did more leads")
    func busiest() async {
        let table = Busy(
            [process(200, parent: 1, "Claude")] + session(11, in: "morse", started: 10)
                + session(21, in: "web", started: 20))
        let lookup = lookup(table)
        _ = await lookup.claudeAppFolders(claudeApp)
        table.work(11, 900)
        table.work(21, 10)
        #expect(paths(await lookup.claudeAppFolders(claudeApp)) == ["morse", "web"])
    }

    @Test("A session in a folder that isn't a repository below home, or that macOS guards, is skipped")
    func scannableOnly() async {
        let table = Busy(
            [process(200, parent: 1, "Claude")]
                + session(11, in: "Documents/app", started: 30)
                + session(21, in: "Downloads/x", started: 20)
                + [
                    process(40, parent: 200, "disclaimer", started: 40),
                    process(41, parent: 40, "claude", started: 40, executable: codeBinary, folder: "/tmp/repo"),
                ]
                + session(51, in: "morse", started: 1))
        #expect(paths(await lookup(table).claudeAppFolders(claudeApp)) == ["morse"])
        let home = Busy([process(200, parent: 1, "Claude")] + session(11, in: "", started: 1))
        #expect(await lookup(home).claudeAppFolders(claudeApp).isEmpty)
        let noRepo = ProjectLookup(
            table: table, isRepository: { _ in false }, repository: repository, activity: SessionActivity())
        #expect(await noRepo.claudeAppFolders(claudeApp).isEmpty)
    }

    @Test("Other apps' Claude Code sessions don't count for the Claude app, nor the Claude app's for a terminal")
    func otherApps() async {
        let table = Busy(
            [process(100, parent: 1, "Terminal"), process(200, parent: 1, "Claude")]
                + [process(101, parent: 100, "claude", executable: codeBinary, folder: home + "/terminal-repo")]
                + session(11, in: "desktop-repo", started: 1))
        #expect(paths(await lookup(table).claudeAppFolders(claudeApp)) == ["desktop-repo"])
        #expect(paths(await lookup(table).claudeAppFolders(finderTerminal)) == [])
        #expect(lookup(table).folder(for: finderTerminal)?.lastPathComponent == "terminal-repo")
        let chatGPT = FrontApp(name: "ChatGPT", bundleID: "com.openai.chat", pid: 200)
        #expect(await lookup(table).claudeAppFolders(chatGPT).isEmpty)
        #expect(!ProjectLookup.looksUp(chatGPT))
        #expect(ProjectLookup.looksUp(claudeApp) && ProjectLookup.looksUp(finderTerminal))
    }

    @Test("A worktree's .git file names its repository")
    func worktreeRepository() throws {
        let root = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let worktree = root.appendingPathComponent("repo/.claude/worktrees/x")
        try FileManager.default.createDirectory(
            at: worktree.appendingPathComponent("App"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(
            at: root.appendingPathComponent("repo/.git"), withIntermediateDirectories: true)
        try "gitdir: \(root.path)/repo/.git/worktrees/x\n".write(
            to: worktree.appendingPathComponent(".git"), atomically: true, encoding: .utf8)
        let repo = root.appendingPathComponent("repo").standardizedFileURL
        #expect(ProjectScanner.mainRepository(of: worktree.appendingPathComponent("App")).path == repo.path)
        #expect(ProjectScanner.mainRepository(of: repo).path == repo.path)
    }
}
