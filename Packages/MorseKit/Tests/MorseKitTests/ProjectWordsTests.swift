import Foundation
import Testing

@testable import MorseContext
@testable import MorseCore
@testable import MorsePipeline
@testable import MorseSpeech

// MARK: - Spoken forms

@Suite struct SpokenFormTests {
    private func written(for said: String, in list: WordList) -> String? {
        list.entries.first { $0.said == said }?.written
    }

    @Test(
        "File names are said the way people say them",
        arguments: [
            ("AppModel.swift", "app model dot swift"),
            ("CoreTests.swift", "core tests dot swift"),
            ("project.yml", "project dot y m l"),
            ("README.md", "readme dot m d"),
            ("AGENTS.md", "agents dot m d"),
            ("index.tsx", "index dot t s x"),
            ("test_pipeline.py", "test underscore pipeline dot p y"),
            ("use-effect.ts", "use effect dot t s"),
            (".gitignore", "dot gitignore"),
        ])
    func fileNames(name: String, said: String) {
        let list = SpokenForms.words(files: [name])
        #expect(written(for: said, in: list) == name)
    }

    @Test("A spelled extension works without the 'dot', which the speech model often drops")
    func dotless() {
        let list = SpokenForms.words(files: ["project.yml"])
        #expect(written(for: "project y m l", in: list) == "project.yml")
    }

    @Test("A file's name without its extension is listed too")
    func fileStem() {
        let list = SpokenForms.words(files: ["AppModel.swift"])
        #expect(written(for: "app model", in: list) == "AppModel")
    }

    @Test(
        "Code names split at capitals, underscores and dashes",
        arguments: [
            ("getUserById", "get user by id"),
            ("ParakeetSpeech", "parakeet speech"),
            ("SpeechToText", "speech to text"),
            ("URLSession", "url session"),
            ("api_key", "api underscore key"),
            ("Transcript.clean", "transcript dot clean"),
            ("Audio.loudness", "audio dot loudness"),
            ("sha256Digest", "sha 256 digest"),
        ])
    func symbols(name: String, said: String) {
        let list = SpokenForms.words(symbols: [name])
        #expect(written(for: said, in: list) == name)
    }

    @Test("Short capitals can be spelled out too")
    func acronymsSpelled() {
        let list = SpokenForms.words(symbols: ["URLSession"])
        #expect(written(for: "u r l session", in: list) == "URLSession")
    }

    @Test("snake_case can be said without the underscore")
    func snakeWithoutUnderscore() {
        let list = SpokenForms.words(symbols: ["api_key"])
        #expect(written(for: "api key", in: list) == "api_key")
    }

    @Test("Plain lowercase words aren't listed: they're already written that way")
    func identityDropped() {
        let list = SpokenForms.words(folders: ["docs", "evals"], symbols: ["stop", "finish"])
        #expect(list.entries.isEmpty)
    }

    @Test("One-word type names are listed only when long enough not to be everyday words")
    func singleWordTypes() {
        let list = SpokenForms.words(symbols: ["Inserter", "Audio", "Mode"])
        #expect(written(for: "inserter", in: list) == "Inserter")
        #expect(written(for: "audio", in: list) == nil)
        #expect(written(for: "mode", in: list) == nil)
    }

    @Test("One-word folder names aren't listed: 'the app' shouldn't become 'the App'")
    func singleWordFolders() {
        let list = SpokenForms.words(folders: ["App", "Packages", "MorseKit"])
        #expect(written(for: "app", in: list) == nil)
        #expect(written(for: "packages", in: list) == nil)
        #expect(written(for: "morse kit", in: list) == "MorseKit")
    }

    @Test("Very long names are skipped")
    func longNamesSkipped() {
        let list = SpokenForms.words(symbols: ["thisIsAVeryLongFunctionNameThatNobodyWouldEverSayOutLoud"])
        #expect(list.entries.isEmpty)
    }
}

// MARK: - .gitignore

@Suite struct GitIgnoreTests {
    @Test(
        "Patterns match the way git matches them",
        arguments: [
            ("*.log", "debug.log", false, true),
            ("*.log", "logs/debug.log", false, true),
            ("build/", "build", true, true),
            ("build/", "build", false, false),
            ("build/", "src/build", true, true),
            ("/dist", "dist", true, true),
            ("/dist", "src/dist", true, false),
            ("docs/*.md", "docs/a.md", false, true),
            ("docs/*.md", "docs/sub/a.md", false, false),
            ("**/cache", "a/b/cache", true, true),
            ("logs/**", "logs/a/b.txt", false, true),
            ("a/**/b", "a/x/y/b", false, true),
            ("a/**/b", "a/b", false, true),
            ("file?.txt", "file1.txt", false, true),
            ("[ab].txt", "b.txt", false, true),
            ("[ab].txt", "c.txt", false, false),
            (".build/", ".build", true, true),
        ])
    func matching(pattern: String, path: String, isDirectory: Bool, ignored: Bool) {
        let ignore = GitIgnore(parsing: pattern)
        #expect((ignore.ignores(path, isDirectory: isDirectory) ?? false) == ignored)
    }

    @Test("A later '!' line brings a file back")
    func negation() {
        let ignore = GitIgnore(parsing: "*.txt\n!keep.txt\n")
        #expect(ignore.ignores("drop.txt", isDirectory: false) == true)
        #expect(ignore.ignores("keep.txt", isDirectory: false) == false)
        #expect(ignore.ignores("other.swift", isDirectory: false) == nil)
    }

    @Test("Comments and blank lines are skipped")
    func comments() {
        let ignore = GitIgnore(parsing: "# a comment\n\n   \n")
        #expect(ignore.ignores("# a comment", isDirectory: false) == nil)
    }

    @Test("A nested .gitignore matches paths relative to its own folder")
    func nested() {
        let ignore = GitIgnore(parsing: "/out\n", base: "web")
        #expect(ignore.ignores("web/out", isDirectory: true) == true)
        #expect(ignore.ignores("out", isDirectory: true) == nil)
        #expect(ignore.ignores("web/src/out", isDirectory: true) == nil)
    }
}

// MARK: - Scanning a project

/// A throwaway project folder on disk.
private struct Folder {
    let url: URL

    init() throws {
        url = FileManager.default.temporaryDirectory.appendingPathComponent("morse-project-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    func write(_ path: String, _ text: String = "") throws {
        let file = url.appendingPathComponent(path)
        try FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: file, atomically: true, encoding: .utf8)
    }

    func remove() { try? FileManager.default.removeItem(at: url) }
}

@Suite struct ProjectScannerTests {
    @Test("File, folder and code names are found")
    func findsNames() throws {
        let folder = try Folder()
        defer { folder.remove() }
        try folder.write("App/AppModel.swift", "final class AppModel {\n    func startListening() {}\n}\n")
        try folder.write(
            "Sources/MorseCore/Transcript.swift", "public enum Transcript {\n    public static func clean() {}\n}\n")
        try folder.write("project.yml")

        let names = ProjectScanner().scan(folder.url)
        #expect(names.files.contains("AppModel.swift"))
        #expect(names.files.contains("project.yml"))
        #expect(names.folders.contains("MorseCore"))
        #expect(names.symbols.contains("AppModel"))
        #expect(names.symbols.contains("startListening"))
        #expect(names.symbols.contains("Transcript.clean"))
        #expect(names.symbols.contains("appModel.startListening"))
    }

    @Test("What .gitignore leaves out isn't scanned, at any depth")
    func respectsGitIgnore() throws {
        let folder = try Folder()
        defer { folder.remove() }
        try folder.write(".gitignore", "Generated/\n*.secret.swift\n")
        try folder.write("Generated/BigGenerated.swift", "struct BigGenerated {}")
        try folder.write("Sources/ApiKeys.secret.swift", "struct ApiKeys {}")
        try folder.write("web/.gitignore", "/out\n")
        try folder.write("web/out/OutputFile.js")
        try folder.write("web/src/MainView.tsx")

        let names = ProjectScanner().scan(folder.url)
        #expect(!names.folders.contains("Generated"))
        #expect(!names.files.contains("BigGenerated.swift"))
        #expect(!names.files.contains("ApiKeys.secret.swift"))
        #expect(!names.symbols.contains("ApiKeys"))
        #expect(!names.files.contains("OutputFile.js"))
        #expect(names.files.contains("MainView.tsx"))
    }

    @Test("Heavy folders are skipped even without a .gitignore")
    func skipsHeavyFolders() throws {
        let folder = try Folder()
        defer { folder.remove() }
        try folder.write("node_modules/leftPad/index.js")
        try folder.write(".git/HEAD")
        try folder.write("src/RealCode.ts")

        let names = ProjectScanner().scan(folder.url)
        #expect(!names.folders.contains("leftPad"))
        #expect(names.files.contains("RealCode.ts"))
    }

    @Test("A repository inside the project, like a worktree, isn't scanned")
    func skipsNestedRepositories() throws {
        let folder = try Folder()
        defer { folder.remove() }
        try folder.write(".claude/worktrees/copy/.git", "gitdir: elsewhere")
        try folder.write(".claude/worktrees/copy/CopiedFile.swift")
        try folder.write("Mine.swift")

        let names = ProjectScanner().scan(folder.url)
        #expect(!names.files.contains("CopiedFile.swift"))
        #expect(names.files.contains("Mine.swift"))
    }

    @Test("The number of files looked at is capped")
    func capsFiles() throws {
        let folder = try Folder()
        defer { folder.remove() }
        for index in 0..<30 { try folder.write("File\(index).swift") }

        var scanner = ProjectScanner()
        scanner.maxFiles = 10
        #expect(scanner.scan(folder.url).files.count == 10)
    }

    @Test("Only the start of a big file is read for names")
    func capsBytes() throws {
        let folder = try Folder()
        defer { folder.remove() }
        let padding = String(repeating: "// filler line\n", count: 200)
        try folder.write("Big.swift", "struct EarlyType {}\n" + padding + "struct LateType {}\n")

        var scanner = ProjectScanner()
        scanner.maxBytesPerFile = 200
        let names = scanner.scan(folder.url)
        #expect(names.symbols.contains("EarlyType"))
        #expect(!names.symbols.contains("LateType"))
    }

    @Test("The scan stops at its time limit")
    func capsTime() throws {
        let folder = try Folder()
        defer { folder.remove() }
        for index in 0..<50 { try folder.write("Dir\(index)/File\(index).swift") }

        var scanner = ProjectScanner()
        scanner.timeLimit = .zero
        #expect(scanner.scan(folder.url).files.isEmpty)
    }

    @Test(
        "Folders macOS guards with a permission prompt are never scanned",
        arguments: ["Documents/app", "Desktop/app", "Downloads/app", "Library/Mobile Documents/x"])
    func notProtected(path: String) {
        let folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(path)
        #expect(ProjectScanner.isProtected(folder))
        #expect(ProjectScanner().scan(folder) == ProjectNames())
    }

    @Test("Other folders under home can be scanned")
    func notProtectedElsewhere() {
        let folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("code/DocumentsApp")
        #expect(!ProjectScanner.isProtected(folder))
    }

    @Test("The home folder is never scanned")
    func notHome() {
        let names = ProjectScanner().scan(FileManager.default.homeDirectoryForCurrentUser)
        #expect(names == ProjectNames())
    }
}

// MARK: - Caching per project

@Suite struct ProjectWordsCacheTests {
    @Test("A project is scanned once, then again once its words go stale")
    func refreshesWhenStale() async throws {
        let folder = try Folder()
        defer { folder.remove() }
        try folder.write("FirstFile.swift")

        let cache = ProjectWords(freshFor: .seconds(60))
        let first = await cache.words(for: folder.url, now: .now)
        #expect(first.entries.contains { $0.written == "FirstFile.swift" })

        try folder.write("SecondFile.swift")
        let cached = await cache.words(for: folder.url, now: .now)
        #expect(!cached.entries.contains { $0.written == "SecondFile.swift" })

        let later = await cache.words(for: folder.url, now: .now.addingTimeInterval(61))
        #expect(later.entries.contains { $0.written == "SecondFile.swift" })
    }
}

// MARK: - Finding Claude Code in the terminal

private struct FakeProcesses: ProcessTable {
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

private func process(
    _ pid: Int32, parent: Int32, _ name: String, started: TimeInterval = 0, executable: String? = nil,
    arguments: [String] = [], folder: String? = nil
) -> FakeProcesses.Fake {
    FakeProcesses.Fake(
        process: RunningProcess(pid: pid, parent: parent, name: name, started: Date(timeIntervalSince1970: started)),
        executable: executable ?? "/bin/\(name)", arguments: arguments, folder: folder)
}

private let terminal = FrontApp(name: "Terminal", bundleID: "com.apple.Terminal", pid: 100)
private let claudeBinary = "/Users/me/.local/share/claude/versions/2.1.309"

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
        #expect(ClaudeCodeFinder(table: table).projectFolder(for: terminal) == URL(fileURLWithPath: "/code/morse"))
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
        #expect(ClaudeCodeFinder(table: table).projectFolder(for: terminal) == URL(fileURLWithPath: "/code/web"))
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
        #expect(ClaudeCodeFinder(table: table).projectFolder(for: terminal) == URL(fileURLWithPath: "/code/new"))
    }

    @Test("Claude Code under another app doesn't count")
    func otherAppsIgnored() {
        let table = FakeProcesses(fakes: [
            process(100, parent: 1, "Terminal"),
            process(200, parent: 1, "Claude"),
            process(201, parent: 200, "claude", executable: claudeBinary, folder: "/code/desktop"),
        ])
        #expect(ClaudeCodeFinder(table: table).projectFolder(for: terminal) == nil)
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
        #expect(finder.projectFolder(for: terminal) == nil)
        #expect(Array(finder.shellFolders(for: terminal)) == [URL(fileURLWithPath: "/code/morse")])
    }

    @Test("With several shells open, the one started last comes first")
    func newestShell() {
        let table = FakeProcesses(fakes: [
            process(100, parent: 1, "Terminal"),
            process(102, parent: 100, "zsh", started: 10, folder: "/code/old"),
            process(104, parent: 100, "bash", started: 20, folder: "/code/new"),
        ])
        #expect(
            Array(ClaudeCodeFinder(table: table).shellFolders(for: terminal)) == [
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
        #expect(inRepo.folder(for: terminal)?.path == app.path)
        let notRepo = ProjectLookup(table: table, isRepository: { _ in false })
        #expect(notRepo.folder(for: terminal) == nil)
        let outside = FakeProcesses(fakes: [
            process(100, parent: 1, "Terminal"),
            process(102, parent: 100, "zsh", folder: "/tmp/repo"),
        ])
        #expect(ProjectLookup(table: outside, isRepository: { _ in true }).folder(for: terminal) == nil)
    }

    @Test("sh running a script isn't the user's shell")
    func scriptShells() {
        let table = FakeProcesses(fakes: [
            process(100, parent: 1, "Terminal"),
            process(102, parent: 100, "zsh", started: 10, folder: "/code/morse"),
            process(103, parent: 102, "sh", started: 20, folder: "/code/morse/scripts"),
        ])
        #expect(
            Array(ClaudeCodeFinder(table: table).shellFolders(for: terminal)) == [URL(fileURLWithPath: "/code/morse")])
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
        #expect(lookup.folder(for: terminal) == URL(fileURLWithPath: "/code/claude"))
    }

    @Test(
        "A shell in a folder macOS guards is never looked in", arguments: ["Documents/app", "Desktop", "Downloads/x"])
    func protectedShell(folder: String) {
        let path = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(folder).path
        let table = FakeProcesses(fakes: [
            process(100, parent: 1, "Terminal"),
            process(102, parent: 100, "zsh", folder: path),
        ])
        #expect(ProjectLookup(table: table, isRepository: { _ in true }).folder(for: terminal) == nil)
    }

    @Test("A shell under an app that isn't a terminal gives nothing")
    func shellInEditor() {
        let table = FakeProcesses(fakes: [
            process(100, parent: 1, "Cursor"),
            process(101, parent: 100, "zsh", folder: "/code/x"),
        ])
        let cursor = FrontApp(name: "Cursor", bundleID: "com.todesktop.230313mzl4w4u92", pid: 100)
        #expect(ProjectLookup(table: table, isRepository: { _ in true }).folder(for: cursor) == nil)
    }
}

// MARK: - The pipeline seam

private struct Heard: SpeechToText {
    let name = "Fake"
    let text: String
    func transcribe(_ samples: [Float]) async throws -> String { text }
}

private let speech = (0..<16_000).map { Float(sin(Double($0) / 10)) * 0.1 }

@Suite struct ProjectWordsPipelineTests {
    @Test("The project's words spell what was said")
    func projectWordsApply() async throws {
        let project = SpokenForms.words(files: ["AppModel.swift"])
        let result = try await Pipeline(speech: Heard(text: "open app model dot swift"))
            .run(speech, context: Context(words: project), mode: .dictate)
        #expect(result.outcome == .paste("open AppModel.swift"))
    }

    @Test("The user's own words win over the project's")
    func userWordsWin() async throws {
        let project = WordList(entries: [.init(said: "app model", written: "AppModel")])
        let mine = WordList(entries: [.init(said: "app model", written: "app_model")])
        let result = try await Pipeline(speech: Heard(text: "rename app model"), words: mine)
            .run(speech, context: Context(words: project), mode: .dictate)
        #expect(result.outcome == .paste("rename app_model"))
    }

    @Test("The project's words win over the starter list, and the user's win over both")
    func layers() async throws {
        let starter = WordList(entries: [.init(said: "app model", written: "app model")])
        let project = WordList(entries: [.init(said: "app model", written: "AppModel")])
        let pipeline = Pipeline(speech: Heard(text: "rename app model"), starter: starter)
        let result = try await pipeline.run(speech, context: Context(words: project), mode: .dictate)
        #expect(result.outcome == .paste("rename AppModel"))
    }

    @Test("A long starter list never pushes the user's or the project's words out of the word checker")
    func starterGoesFirst() {
        func plain(_ prefix: String, _ count: Int) -> WordList {
            WordList(entries: (0..<count).map { .init(said: "\(prefix) term\($0)", written: "\(prefix)\($0)") })
        }
        let pipeline = Pipeline(speech: Heard(text: ""), starter: plain("starter", 300), words: plain("mine", 10))
        let terms = ParakeetSpeech.boostTerms(for: pipeline.words(for: Context(words: plain("project", 90))))
        #expect(terms.count == 100)
        #expect(terms.filter { $0.hasPrefix("mine") }.count == 10)
        #expect(terms.filter { $0.hasPrefix("project") }.count == 90)
    }

    @Test("No project, dictation as before")
    func noProject() async throws {
        let result = try await Pipeline(speech: Heard(text: "open app model dot swift"))
            .run(speech, context: Context(), mode: .dictate)
        #expect(result.outcome == .paste("open app model dot swift"))
    }
}

@Suite struct ContextLookupTests {
    @Test("A terminal running Claude Code gives a context with the project's words")
    func terminalWithClaude() async throws {
        let folder = try Folder()
        defer { folder.remove() }
        try folder.write("AppModel.swift")
        let table = FakeProcesses(fakes: [
            process(100, parent: 1, "Terminal"),
            process(101, parent: 100, "claude", executable: claudeBinary, folder: folder.url.path),
        ])
        let context = await Context.lookUp(terminal, with: ProjectLookup(table: table))
        #expect(context.frontApp == terminal)
        #expect(context.words.entries.contains { $0.written == "AppModel.swift" })
    }

    @Test("Any other app gives a context with no extra words")
    func otherApp() async {
        let notes = FrontApp(name: "Notes", bundleID: "com.apple.Notes", pid: 100)
        let table = FakeProcesses(fakes: [
            process(100, parent: 1, "Notes"),
            process(101, parent: 100, "claude", executable: claudeBinary, folder: "/tmp"),
        ])
        let context = await Context.lookUp(notes, with: ProjectLookup(table: table))
        #expect(context.words.entries.isEmpty)
    }

    @Test("A lookup still running after the limit is given up on, not waited for")
    func slowLookupSkipped() async {
        let slow = Task<Context, Never> {
            try? await Task.sleep(for: .seconds(5))
            return Context(words: WordList(entries: [.init(said: "late", written: "Late")]))
        }
        defer { slow.cancel() }
        let started = ContinuousClock.now
        let context = await Context.ready(slow, within: .milliseconds(20))
        #expect(context == nil)
        #expect(started.duration(to: .now) < .seconds(1))
    }

    @Test("A finished lookup is used")
    func readyLookupUsed() async {
        let words = WordList(entries: [.init(said: "app model", written: "AppModel")])
        let done = Task<Context, Never> { Context(words: words) }
        #expect(await Context.ready(done, within: .seconds(1))?.words == words)
    }
}
