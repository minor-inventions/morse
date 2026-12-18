import Foundation
import Testing

@testable import MorseContext
@testable import MorseCore
@testable import MorseDictation

// MARK: - Finding Claude Code in the finderTerminal

struct FakeProcesses: ProcessTable {
    struct Fake {
        let process: RunningProcess
        var executable: String?
        var arguments: [String] = []
        var folder: String?
    }
    let fakes: [Fake]

    func all() -> [RunningProcess] { fakes.map(\.process) }
    func executable(of pid: Int32) -> String? { fakes.first { $0.process.pid == pid }?.executable }
    func arguments(of pid: Int32) -> [String] { fakes.first { $0.process.pid == pid }?.arguments ?? [] }
    func workingDirectory(of pid: Int32) -> URL? {
        fakes.first { $0.process.pid == pid }?.folder.map { URL(fileURLWithPath: $0) }
    }
}

func process(
    _ pid: Int32, parent: Int32, _ name: String, started: TimeInterval = 0, executable: String? = nil,
    arguments: [String] = [], folder: String? = nil
) -> FakeProcesses.Fake {
    FakeProcesses.Fake(
        process: RunningProcess(pid: pid, parent: parent, name: name, started: Date(timeIntervalSince1970: started)),
        executable: executable ?? "/bin/\(name)", arguments: arguments, folder: folder)
}

let finderTerminal = FrontApp(name: "Terminal", bundleID: "com.apple.Terminal", pid: 100)
let claudeBinary = "/Users/me/.local/share/claude/versions/2.1.309"

@Suite struct ClaudeCodeFinderTests {
    @Test("Claude Code under the front terminal gives its project folder")
    func findsProject() {
        let table = FakeProcesses(fakes: [
            process(100, parent: 1, "Terminal"),
            process(101, parent: 100, "login", executable: nil),
            process(102, parent: 101, "zsh"),
            process(
                103, parent: 102, "2.1.309", executable: claudeBinary, arguments: ["claude"], folder: "/code/morse"),
        ])
        #expect(
            ClaudeCodeFinder(table: table).projectFolder(for: finderTerminal) == URL(fileURLWithPath: "/code/morse"))
    }

    @Test("Claude Code installed with npm runs as node, and is found by its arguments")
    func findsNodeInstall() {
        let table = FakeProcesses(fakes: [
            process(100, parent: 1, "Terminal"),
            process(102, parent: 100, "zsh"),
            process(
                103, parent: 102, "node", executable: "/opt/homebrew/bin/node",
                arguments: ["node", "/opt/homebrew/lib/node_modules/@anthropic-ai/claude-code/cli.js"],
                folder: "/code/web"),
        ])
        #expect(ClaudeCodeFinder(table: table).projectFolder(for: finderTerminal) == URL(fileURLWithPath: "/code/web"))
    }

    @Test("With several Claude Codes open, the one started last wins")
    func newestWins() {
        let table = FakeProcesses(fakes: [
            process(100, parent: 1, "Terminal"),
            process(102, parent: 100, "zsh"),
            process(103, parent: 102, "claude", started: 10, executable: claudeBinary, folder: "/code/old"),
            process(104, parent: 100, "zsh"),
            process(105, parent: 104, "claude", started: 20, executable: claudeBinary, folder: "/code/new"),
        ])
        #expect(ClaudeCodeFinder(table: table).projectFolder(for: finderTerminal) == URL(fileURLWithPath: "/code/new"))
    }

    @Test("Claude Code under another app doesn't count")
    func otherAppsIgnored() {
        let table = FakeProcesses(fakes: [
            process(100, parent: 1, "Terminal"),
            process(200, parent: 1, "Claude"),
            process(201, parent: 200, "claude", executable: claudeBinary, folder: "/code/desktop"),
        ])
        #expect(ClaudeCodeFinder(table: table).projectFolder(for: finderTerminal) == nil)
    }

    @Test("Apps that aren't terminals are never looked inside")
    func notATerminal() {
        let table = FakeProcesses(fakes: [
            process(100, parent: 1, "Cursor"),
            process(101, parent: 100, "claude", executable: claudeBinary, folder: "/code/x"),
        ])
        let cursor = FrontApp(name: "Cursor", bundleID: "com.todesktop.230313mzl4w4u92", pid: 100)
        #expect(ClaudeCodeFinder(table: table).projectFolder(for: cursor) == nil)
    }

    @Test("iTerm2's shells hang off its server process, which counts as the terminal")
    func iTermServer() {
        let iterm = FrontApp(name: "iTerm2", bundleID: "com.googlecode.iterm2", pid: 300)
        let table = FakeProcesses(fakes: [
            process(300, parent: 1, "iTerm2"),
            process(310, parent: 1, "iTermServer-3.5.0"),
            process(311, parent: 310, "zsh"),
            process(312, parent: 311, "claude", executable: claudeBinary, folder: "/code/iterm"),
        ])
        #expect(ClaudeCodeFinder(table: table).projectFolder(for: iterm) == URL(fileURLWithPath: "/code/iterm"))
    }

    @Test("A plain shell with no Claude Code isn't Claude Code's folder, but is a shell folder")
    func noClaude() {
        let table = FakeProcesses(fakes: [
            process(100, parent: 1, "Terminal"),
            process(101, parent: 100, "login", executable: nil),
            process(102, parent: 101, "-zsh", folder: "/code/morse"),
            process(103, parent: 102, "vim", folder: "/code/morse/App"),
        ])
        let finder = ClaudeCodeFinder(table: table)
        #expect(finder.projectFolder(for: finderTerminal) == nil)
        #expect(Array(finder.shellFolders(for: finderTerminal)) == [URL(fileURLWithPath: "/code/morse")])
    }

    @Test("With several shells open, the one started last comes first")
    func newestShell() {
        let table = FakeProcesses(fakes: [
            process(100, parent: 1, "Terminal"),
            process(102, parent: 100, "zsh", started: 10, folder: "/code/old"),
            process(104, parent: 100, "bash", started: 20, folder: "/code/new"),
        ])
        #expect(
            Array(ClaudeCodeFinder(table: table).shellFolders(for: finderTerminal)) == [
                URL(fileURLWithPath: "/code/new"), URL(fileURLWithPath: "/code/old"),
            ])
    }

    @Test("A terminal's shell folder is the project only when it's inside a repository below home")
    func shellNeedsRepository() {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let app = home.appendingPathComponent("code/morse/App")
        let table = FakeProcesses(fakes: [
            process(100, parent: 1, "Terminal"),
            process(102, parent: 100, "zsh", folder: app.path),
        ])
        let inRepo = ProjectLookup(table: table, isRepository: { _ in true })
        #expect(inRepo.folder(for: finderTerminal)?.path == app.path)
        let notRepo = ProjectLookup(table: table, isRepository: { _ in false })
        #expect(notRepo.folder(for: finderTerminal) == nil)
        let outside = FakeProcesses(fakes: [
            process(100, parent: 1, "Terminal"),
            process(102, parent: 100, "zsh", folder: "/tmp/repo"),
        ])
        #expect(ProjectLookup(table: outside, isRepository: { _ in true }).folder(for: finderTerminal) == nil)
    }

    @Test("sh running a script isn't the user's shell")
    func scriptShells() {
        let table = FakeProcesses(fakes: [
            process(100, parent: 1, "Terminal"),
            process(102, parent: 100, "zsh", started: 10, folder: "/code/morse"),
            process(103, parent: 102, "sh", started: 20, folder: "/code/morse/scripts"),
        ])
        #expect(
            Array(ClaudeCodeFinder(table: table).shellFolders(for: finderTerminal)) == [
                URL(fileURLWithPath: "/code/morse")
            ])
    }

    @Test("Claude Code's folder wins over the shell it runs in")
    func claudeWins() {
        let table = FakeProcesses(fakes: [
            process(100, parent: 1, "Terminal"),
            process(102, parent: 100, "zsh", started: 30, folder: "/code/shell"),
            process(103, parent: 100, "zsh", started: 10, folder: "/code"),
            process(104, parent: 103, "claude", started: 11, executable: claudeBinary, folder: "/code/claude"),
        ])
        let lookup = ProjectLookup(table: table, isRepository: { _ in true })
        #expect(lookup.folder(for: finderTerminal) == URL(fileURLWithPath: "/code/claude"))
    }

    @Test(
        "A shell in a folder macOS guards is never looked in", arguments: ["Documents/app", "Desktop", "Downloads/x"])
    func protectedShell(folder: String) {
        let path = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(folder).path
        let table = FakeProcesses(fakes: [
            process(100, parent: 1, "Terminal"),
            process(102, parent: 100, "zsh", folder: path),
        ])
        #expect(ProjectLookup(table: table, isRepository: { _ in true }).folder(for: finderTerminal) == nil)
    }

    @Test("A shell under an app that isn't a terminal gives nothing")
    func shellInEditor() {
        let table = FakeProcesses(fakes: [
            process(100, parent: 1, "Cursor"),
            process(101, parent: 100, "zsh", folder: "/code/x"),
        ])
        let cursor = FrontApp(name: "Cursor", bundleID: "com.todesktop.230313mzl4w4u92", pid: 100)
        // Its window shows no file: the shell's folder isn't used instead.
        let lookup = ProjectLookup(table: table, isRepository: { _ in true }, window: { _ in nil })
        #expect(lookup.folder(for: cursor) == nil)
    }
}
