#if os(macOS)
    import Foundation
    import SQLite3
    import Testing

    @testable import MorseSearch

    /// Everything stored about every file: kind, dates, size, words, vector and media moments.
    func storedFiles(_ index: URL) throws -> [String] {
        var db: OpaquePointer?
        defer { sqlite3_close(db) }
        try #require(sqlite3_open(index.appending(path: "Files.sqlite").path, &db) == SQLITE_OK)
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        let sql = """
            SELECT concat_ws('|', path, kind, modified, size, used, name, terms, hex(vector),
                (SELECT group_concat(track || seconds || hex(moments.vector)) FROM
                    (SELECT * FROM moments WHERE path=files.path ORDER BY track, seconds) AS moments),
                path IN mediaDone)
            FROM files JOIN words ON files.rowid=words.rowid ORDER BY path
            """
        try #require(sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK)
        var rows: [String] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            rows.append(String(cString: sqlite3_column_text(statement, 0)))
        }
        return rows
    }

    /// Random edits to a small tree with nested projects.
    struct FileEditor {
        private struct Random: RandomNumberGenerator {
            var state: UInt64
            mutating func next() -> UInt64 {
                state &+= 0x9E37_79B9_7F4A_7C15
                var z = state
                z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
                z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
                return z ^ (z >> 31)
            }
        }

        private var random: Random

        init(seed: UInt64) { random = Random(state: seed) }

        static func start(in store: TestFolder) throws {
            // "Q-old" and "Q0" sort on either side of "Q/", so a loose path range would mix them up.
            for path in [
                "", "P", "P/a", "P/a/b", "P/Q", "P/Q/x", "P/Q/x/y", "P/Q-old", "P/Q0", "P/Ünï", "plain", "plain/z",
            ] {
                for name in 0..<3 { try store.write("Docs/\(path)/\(name).md", "\(path) \(name)") }
            }
            try store.write("Docs/P/Package.swift")
            try store.write("Docs/P/Q/go.mod")
            try store.write("Docs/P/Q-old/go.mod")
        }

        /// Up to three edits, and the folders macOS would report for them.
        mutating func edit(_ docs: URL, round: Int) throws -> Set<URL> {
            let files = FileManager.default
            var events: Set<URL> = []
            for step in 0..<Int.random(in: 1...3, using: &random) {
                let folders =
                    [docs]
                    + (files.enumerator(at: docs, includingPropertiesForKeys: nil)?.compactMap { $0 as? URL } ?? [])
                    .filter(\.hasDirectoryPath).map(\.standardizedFileURL).sorted { $0.path < $1.path }
                let folder = try #require(folders.randomElement(using: &random))
                let other = try #require(folders.randomElement(using: &random))
                let file = folder.appending(path: "\(Int.random(in: 0..<4, using: &random)).md")
                let date = Date(timeIntervalSince1970: Double.random(in: 1e9...2e9, using: &random))
                let new = "new\(round)-\(step)"
                events.insert(folder)
                switch Int.random(in: 0..<11, using: &random) {
                case 0, 1, 2: try Data("round \(round) \(step)".utf8).write(to: file)
                case 3: try? files.removeItem(at: file)
                case 4: try files.setAttributes([.modificationDate: date], ofItemAtPath: folder.path)
                case 5 where files.fileExists(atPath: file.path):
                    try files.setAttributes([.modificationDate: date], ofItemAtPath: file.path)
                case 6, 7:
                    let project = FileTree.isProject(folder)
                    let marker = folder.appending(
                        path: ["go.mod", ".git"].randomElement(using: &random) ?? "go.mod")
                    if files.fileExists(atPath: marker.path) {
                        try files.removeItem(at: marker)
                    } else {
                        try Data().write(to: marker)
                    }
                    // A save deeper inside can be scanned before the marker's own event arrives.
                    let inside = folders.first { $0 != folder && FileScope.contains(folder, $0) }
                    if step == 0, project != FileTree.isProject(folder), let inside { events = [inside] }
                case 8:
                    let made = folder.appending(path: new, directoryHint: .isDirectory)
                    try files.createDirectory(at: made, withIntermediateDirectories: true)
                    try Data("inside".utf8).write(to: made.appending(path: "1.md"))
                    if Bool.random(using: &random) { try Data().write(to: made.appending(path: "Cargo.toml")) }
                case 9 where folder != docs && !FileScope.contains(folder, other):
                    try files.moveItem(at: folder, to: other.appending(path: new))
                    events.formUnion([folder.deletingLastPathComponent().standardizedFileURL, other])
                case 10 where folder != docs && folders.count > 8:
                    try files.removeItem(at: folder)
                    events.insert(folder.deletingLastPathComponent().standardizedFileURL)
                default: break
                }
            }
            return events
        }
    }
#endif
