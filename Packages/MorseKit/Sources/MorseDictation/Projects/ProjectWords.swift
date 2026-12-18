import Foundation
import MorseContext
import MorseSpeech

/// Each project's words, scanned once and kept until they go stale. Only
/// names are kept, in memory, never on disk.
public actor ProjectWords {
    private let scanner: ProjectScanner
    private let freshFor: TimeInterval
    private var cache: [URL: (words: WordList, scanned: Date)] = [:]

    /// Projects kept at once. Switching between a few terminals stays instant.
    static let mostProjects = 8

    public init(scanner: ProjectScanner = ProjectScanner(), freshFor: Duration = .seconds(30)) {
        self.scanner = scanner
        self.freshFor = Double(freshFor.components.seconds) + Double(freshFor.components.attoseconds) / 1e18
    }

    /// The words for the project in `folder`: cached, or scanned now if
    /// there's nothing fresh. A scan takes at most the scanner's time limit.
    public func words(for folder: URL, now: Date = .now) -> WordList {
        // Looking for .git above a protected folder would itself ask for permission.
        guard !ProjectScanner.isProtected(folder) else { return .empty }
        let root = ProjectScanner.projectRoot(containing: folder)
        if let hit = cache[root], now.timeIntervalSince(hit.scanned) < freshFor { return hit.words }
        // Names aren't kept past their use: stale projects are dropped.
        cache = cache.filter { now.timeIntervalSince($0.value.scanned) < freshFor }
        let words = scanner.scan(root).words
        if cache.count >= Self.mostProjects, let oldest = cache.min(by: { $0.value.scanned < $1.value.scanned })?.key {
            cache[oldest] = nil
        }
        cache[root] = (words, now)
        return words
    }
}

/// Looks up the project words for the app in front, when it's a terminal: the
/// names in the project Claude Code is working on there, or else in the git
/// repository a shell in it sits in. In the Claude app, the projects its Code tab's
/// sessions work in. In a code editor, the repository of the file its
/// front window shows, or of the workspace it names (`EditorProject.swift`).
public struct ProjectLookup: Sendable {
    let finder: ClaudeCodeFinder
    let words: ProjectWords
    let isRepository: @Sendable (URL) -> Bool
    let repository: @Sendable (URL) -> URL
    let activity: SessionActivity
    /// The front editor window's file and title (`EditorWindow.read`).
    let window: @Sendable (FrontApp) -> EditorWindow?
    /// Where editors keep their state: ~/Library/Application Support.
    let applicationSupport: URL

    public init(
        table: any ProcessTable = SystemProcesses(), words: ProjectWords = ProjectWords(),
        isRepository: @escaping @Sendable (URL) -> Bool = ProjectScanner.isInRepository,
        repository: @escaping @Sendable (URL) -> URL = ProjectScanner.mainRepository(of:),
        activity: SessionActivity = SessionActivity(),
        window: @escaping @Sendable (FrontApp) -> EditorWindow? = EditorWindow.read,
        applicationSupport: URL = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support")
    ) {
        finder = ClaudeCodeFinder(table: table)
        self.words = words
        self.isRepository = isRepository
        self.repository = repository
        self.activity = activity
        self.window = window
        self.applicationSupport = applicationSupport
    }

    /// Whether a project is looked up for `app` at all: a terminal, a code editor, or the Claude app.
    public static func looksUp(_ app: FrontApp) -> Bool {
        ClaudeCodeFinder.isTerminal(app) || ClaudeCodeFinder.isClaudeApp(app) || Place(app) == .codeEditor
    }

    /// The project's folder and words, or nil when the app in front isn't a terminal
    /// with Claude Code running or a shell sitting in a repository, the Claude app
    /// with a Code session in one, or an editor whose window shows a file or workspace in one. In the Claude app, the most active project's folder
    /// and the names of up to two projects, the most active one's winning.
    public func lookUp(_ app: FrontApp) async -> (folder: URL, words: WordList)? {
        if ClaudeCodeFinder.isClaudeApp(app) {
            let folders = await claudeAppFolders(app)
            guard let first = folders.first else { return nil }
            var names = WordList.empty
            for folder in folders.reversed() { names = names.adding(await words.words(for: folder)) }
            return (first, names)
        }
        guard let folder = folder(for: app) else { return nil }
        return (folder, await words.words(for: folder))
    }

    /// Inside a git repository below the home folder, and outside the folders macOS guards.
    func isScannable(_ folder: URL) -> Bool {
        let home = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL.path
        guard folder.standardizedFileURL.path.hasPrefix(home + "/") else { return false }
        return !ProjectScanner.isProtected(folder) && isRepository(folder)
    }

    /// Claude Code's folder, else the newest shell's, if that's inside a git repository
    /// below the home folder: a prompt in ~, ~/Downloads or /tmp isn't scanned. In an
    /// editor, its window's project folder (`editorFolder`).
    func folder(for app: FrontApp) -> URL? {
        if Place(app) == .codeEditor { return editorFolder(for: app) }
        if let folder = finder.projectFolder(for: app) { return folder }
        guard let shell = finder.shellFolders(for: app).first(where: { _ in true }) else { return nil }
        return isScannable(shell) ? shell : nil
    }
}
