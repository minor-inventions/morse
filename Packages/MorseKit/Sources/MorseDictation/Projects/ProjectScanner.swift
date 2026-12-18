import Foundation
import MorseCore
import MorseSpeech

/// The names in a project: what its files and folders are called, and the
/// types and functions declared near the top of its source files. Names only:
/// what a file says beyond that is never kept.
public struct ProjectNames: Sendable, Equatable {
    public var files: [String] = []
    public var folders: [String] = []
    /// Types, functions, and static members as "Type.member".
    public var symbols: [String] = []
    /// Modules the code imports ("FluidAudio").
    public var modules: [String] = []

    public init() {}

    /// How each name is said, as a word list.
    public var words: WordList {
        SpokenForms.words(files: files, folders: folders + modules, symbols: symbols)
    }
}

/// Walks a project folder for its names, leaving out what `.gitignore` leaves
/// out. Capped in files, bytes and time, so a huge folder costs no more than a small one.
public struct ProjectScanner: Sendable {
    /// Files and folders looked at, in all.
    public var maxFiles = 5_000
    /// Source files read for type and function names.
    public var maxSourceFiles = 500
    /// How much of each source file is read. Declarations near the top are the ones that matter.
    public var maxBytesPerFile = 16_384
    public var maxDepth = 8
    /// Names kept, of each kind.
    public var maxNames = 1_500
    public var timeLimit: Duration = .milliseconds(250)

    public init() {}

    /// Folders skipped even when nothing ignores them: dependencies and build output.
    static let skipped: Set<String> = [
        ".git", "node_modules", ".build", "DerivedData", "Pods", "Carthage", ".swiftpm", "build", "dist",
        "out", ".next", ".nuxt", "target", "vendor", "__pycache__", ".venv", "venv", ".tox", ".gradle",
        ".idea", ".cache", "coverage", "xcuserdata",
    ]

    static let sourceExtensions: Set<String> = [
        "swift", "ts", "tsx", "js", "jsx", "mjs", "py", "go", "rs", "kt", "java", "rb", "m", "h", "c", "cpp",
        "cs", "scala", "php", "ex", "dart", "vue", "svelte",
    ]

    /// Folders macOS asks permission for before an app may read them. A
    /// project there is skipped rather than show the user a prompt.
    public static func isProtected(_ folder: URL) -> Bool {
        let path = folder.standardizedFileURL.path
        let home = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL.path
        let protected =
            ["Documents", "Desktop", "Downloads", "Library/Mobile Documents", "Library/CloudStorage"]
            .map { home + "/" + $0 } + ["/Volumes"]
        return protected.contains { path == $0 || path.hasPrefix($0 + "/") }
    }

    /// Whether `folder` is inside a git repository below the home folder.
    @Sendable public static func isInRepository(_ folder: URL) -> Bool {
        FileManager.default.fileExists(atPath: projectRoot(containing: folder).appendingPathComponent(".git").path)
    }

    /// The repository `folder` is in (the nearest folder above it with `.git`),
    /// or `folder` itself when it's not in one.
    public static func projectRoot(containing folder: URL) -> URL {
        let home = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL.path
        var candidate = folder.standardizedFileURL
        for _ in 0..<12 {
            if FileManager.default.fileExists(atPath: candidate.appendingPathComponent(".git").path) {
                return candidate
            }
            let parent = candidate.deletingLastPathComponent()
            if parent.path == candidate.path || parent.path == home { break }
            candidate = parent
        }
        return folder.standardizedFileURL
    }

    public func scan(_ root: URL) -> ProjectNames {
        var names = ProjectNames()
        let root = root.standardizedFileURL
        let home = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL
        // A terminal sitting in ~ or / isn't a project.
        guard root.path != home.path, root.path != "/", !Self.isProtected(root) else { return names }

        let deadline = ContinuousClock.now.advanced(by: timeLimit)
        var seen = (files: Set<String>(), folders: Set<String>(), symbols: Set<String>(), modules: Set<String>())
        var looked = 0
        var sourcesRead = 0
        // Breadth first, so a capped scan keeps the names nearest the top.
        var queue: [(url: URL, path: String, depth: Int, ignores: [GitIgnore])] = [(root, "", 0, [])]
        var next = 0
        let keys: [URLResourceKey] = [.isDirectoryKey, .isSymbolicLinkKey]

        walk: while next < queue.count {
            guard ContinuousClock.now < deadline else { break }
            let folder = queue[next]
            next += 1
            var ignores = folder.ignores
            let ignoreFile = folder.url.appendingPathComponent(".gitignore")
            if let text = try? String(contentsOf: ignoreFile, encoding: .utf8) {
                ignores.append(GitIgnore(parsing: text, base: folder.path))
            }
            guard
                let items = try? FileManager.default.contentsOfDirectory(
                    at: folder.url, includingPropertiesForKeys: keys, options: [])
            else { continue }

            for item in items.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
                guard looked < maxFiles, ContinuousClock.now < deadline else { break walk }
                let name = item.lastPathComponent
                let values = try? item.resourceValues(forKeys: Set(keys))
                if values?.isSymbolicLink == true { continue }
                let isDirectory = values?.isDirectory == true
                let path = folder.path.isEmpty ? name : folder.path + "/" + name
                if isDirectory && Self.skipped.contains(name) { continue }
                if Self.isIgnored(path, isDirectory: isDirectory, by: ignores) { continue }
                looked += 1

                if isDirectory {
                    // Another repository inside this one (a worktree, a vendored checkout): not this project.
                    if FileManager.default.fileExists(atPath: item.appendingPathComponent(".git").path) { continue }
                    if seen.folders.count < maxNames, seen.folders.insert(name).inserted { names.folders.append(name) }
                    if folder.depth + 1 < maxDepth { queue.append((item, path, folder.depth + 1, ignores)) }
                    continue
                }
                if seen.files.count < maxNames, seen.files.insert(name).inserted { names.files.append(name) }
                guard sourcesRead < maxSourceFiles, seen.symbols.count < maxNames || seen.modules.count < maxNames,
                    Self.sourceExtensions.contains(item.pathExtension.lowercased())
                else { continue }
                sourcesRead += 1
                let text = Self.head(of: item, bytes: maxBytesPerFile)
                let found = Self.declarations(in: text, includeSymbols: seen.symbols.count < maxNames)
                for symbol in found.symbols where seen.symbols.count < maxNames {
                    if seen.symbols.insert(symbol).inserted { names.symbols.append(symbol) }
                }
                for module in found.modules where seen.modules.count < maxNames {
                    if seen.modules.insert(module).inserted { names.modules.append(module) }
                }
            }
        }
        return names
    }

    /// The nearest `.gitignore` with an opinion wins, as in git.
    static func isIgnored(_ path: String, isDirectory: Bool, by ignores: [GitIgnore]) -> Bool {
        for ignore in ignores.reversed() {
            if let verdict = ignore.ignores(path, isDirectory: isDirectory) { return verdict }
        }
        return false
    }

    /// The first `bytes` of a file, as text. Read only to find names; not kept.
    private static func head(of url: URL, bytes: Int) -> String {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return "" }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: bytes) else { return "" }
        return String(decoding: data, as: UTF8.self)
    }

    // Anchor matches at each line in the file. One level of nesting is a tab or up to four spaces.
    // The possessive + skips backtracking on deeper lines.
    // \h and \v keep a modifier or attribute from swallowing the next line.
    // swift-format-ignore
    private static let declaration = try! NSRegularExpression(
        pattern:
            #"^(\t| {0,4}+)((?:(?:public|private|internal|fileprivate|open|static|final|class|export|default|async|override|abstract|pub|nonisolated|mutating|indirect|@\w+(?:\([^)\v]*\))?)\h+)*)(class|struct|enum|protocol|actor|extension|func|interface|type|def|fn|function|trait|typealias|object|let|var|const)\h+([A-Za-z_][A-Za-z0-9_]*)"#,
        options: .anchorsMatchLines)
    // swift-format-ignore
    private static let importLine = try! NSRegularExpression(
        pattern: #"^(?:@\w+\h+)*import\h+(?:(?:class|struct|enum|protocol|func|var|typealias)\h+)?([A-Za-z_][A-Za-z0-9_]*)"#,
        options: .anchorsMatchLines)

    private static func groups(_ regex: NSRegularExpression, in text: String) -> [[Substring]] {
        let range = NSRange(text.startIndex..., in: text)
        return regex.matches(in: text, range: range).map { match in
            (1..<match.numberOfRanges).map { index in
                Range(match.range(at: index), in: text).map { text[$0] } ?? ""
            }
        }
    }

    private static let typeKinds: Set<String> = [
        "class", "struct", "enum", "protocol", "actor", "extension", "interface", "trait", "object",
    ]

    /// Top-level declarations, the functions and types one level in, and
    /// static members as "Type.member". Found by reading lines, not by parsing.
    private static func declarations(in text: String, includeSymbols: Bool) -> (symbols: [String], modules: [String]) {
        let modules = groups(importLine, in: text).map { String($0[0]) }
        guard includeSymbols else { return ([], modules) }
        var symbols: [String] = []
        var currentType: String?
        for found in groups(declaration, in: text) {
            let (indent, modifiers) = (found[0], found[1])
            let kind = String(found[2])
            let name = String(found[3])
            if indent.isEmpty {
                currentType = typeKinds.contains(kind) ? name : nil
                symbols.append(name)
            } else {
                let isVariable = kind == "let" || kind == "var" || kind == "const"
                if !isVariable { symbols.append(name) }
                if let currentType, !typeKinds.contains(kind) {
                    if modifiers.contains("static") {
                        symbols.append(currentType + "." + name)
                    } else if !isVariable {
                        // Swift names a value after its type (`let recorder = Recorder()`),
                        // so `recorder.stop` is the likeliest way to call `stop`.
                        symbols.append(currentType.prefix(1).lowercased() + currentType.dropFirst() + "." + name)
                    }
                }
            }
        }
        return (symbols, modules)
    }
}
