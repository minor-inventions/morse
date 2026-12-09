import Foundation
import MorseCore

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
/// repository a shell in it sits in.
public struct ProjectLookup: Sendable {
    let finder: ClaudeCodeFinder
    let words: ProjectWords
    let isRepository: @Sendable (URL) -> Bool

    public init(
        table: any ProcessTable = SystemProcesses(), words: ProjectWords = ProjectWords(),
        isRepository: @escaping @Sendable (URL) -> Bool = ProjectScanner.isInRepository
    ) {
        finder = ClaudeCodeFinder(table: table)
        self.words = words
        self.isRepository = isRepository
    }

    /// The project's folder and words, or nil when the app in front isn't a terminal
    /// with Claude Code running or a shell sitting in a repository.
    public func lookUp(_ app: FrontApp) async -> (folder: URL, words: WordList)? {
        guard let folder = folder(for: app) else { return nil }
        return (folder, await words.words(for: folder))
    }

    /// Claude Code's folder, else the newest shell's, if that's inside a git repository
    /// below the home folder: a prompt in ~, ~/Downloads or /tmp isn't scanned.
    func folder(for app: FrontApp) -> URL? {
        if let folder = finder.projectFolder(for: app) { return folder }
        guard let shell = finder.shellFolders(for: app).first(where: { _ in true }) else { return nil }
        let home = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL.path
        guard shell.standardizedFileURL.path.hasPrefix(home + "/") else { return nil }
        return !ProjectScanner.isProtected(shell) && isRepository(shell) ? shell : nil
    }
}
