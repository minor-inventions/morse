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

/// Looks up the project words for the app in front: the names in the project
/// Claude Code is working on, when it's running in a terminal there.
public struct ProjectLookup: Sendable {
    let finder: ClaudeCodeFinder
    let words: ProjectWords

    public init(table: any ProcessTable = SystemProcesses(), words: ProjectWords = ProjectWords()) {
        finder = ClaudeCodeFinder(table: table)
        self.words = words
    }

    /// The project's folder and words, or nil when the app in front isn't a
    /// terminal running Claude Code.
    public func lookUp(_ app: FrontApp) async -> (folder: URL, words: WordList)? {
        guard let folder = finder.projectFolder(for: app) else { return nil }
        return (folder, await words.words(for: folder))
    }
}
