import Foundation
import SQLite3

/// Only the index actor opens this store. The shared service has no network or planner dependency.
final class FileDatabase {
    enum Failure: Error { case storage }
    private let db: OpaquePointer
    private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    init(directory: URL) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        #if os(macOS)
            var folder = directory
            var attributes = URLResourceValues()
            attributes.isExcludedFromBackup = true
            try folder.setResourceValues(attributes)
        #endif
        var handle: OpaquePointer?
        let code = sqlite3_open(directory.appending(path: "Files.sqlite").path, &handle)
        guard code == SQLITE_OK, let handle else {
            sqlite3_close(handle)
            throw Failure.storage
        }
        db = handle
        try execute("PRAGMA secure_delete=ON")
        try execute("CREATE TABLE IF NOT EXISTS model(revision TEXT)")
        try execute(
            """
            CREATE TABLE IF NOT EXISTS files(
                path TEXT PRIMARY KEY, kind TEXT, modified REAL, size INTEGER, used REAL, vector BLOB
            )
            """)
        try execute(
            """
            CREATE TABLE IF NOT EXISTS moments(
                path TEXT, track TEXT, seconds INTEGER, vector BLOB NOT NULL,
                PRIMARY KEY(path, track, seconds)
            )
            """)
        try execute("CREATE TABLE IF NOT EXISTS mediaDone(path TEXT PRIMARY KEY)")
        try execute("CREATE VIRTUAL TABLE IF NOT EXISTS words USING fts5(name, terms)")
    }

    deinit { sqlite3_close(db) }

    private func execute(_ sql: String) throws {
        guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else { throw Failure.storage }
    }

    private func run(
        _ sql: String, _ strings: [String] = [], vector: [Float]? = nil,
        row: (OpaquePointer) -> Void = { _ in }
    ) throws {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw Failure.storage
        }
        defer { sqlite3_finalize(statement) }
        for (i, text) in strings.enumerated() {
            guard sqlite3_bind_text(statement, Int32(i + 1), text, -1, Self.transient) == SQLITE_OK else {
                throw Failure.storage
            }
        }
        if let vector {
            let result = vector.withUnsafeBytes {
                sqlite3_bind_blob(statement, Int32(strings.count + 1), $0.baseAddress, Int32($0.count), Self.transient)
            }
            guard result == SQLITE_OK else { throw Failure.storage }
        }
        while true {
            try Task.checkCancellation()
            switch sqlite3_step(statement) {
            case SQLITE_ROW: row(statement)
            case SQLITE_DONE: return
            default: throw Failure.storage
            }
        }
    }

    func transaction(_ change: () throws -> Void) throws {
        try execute("BEGIN")
        do {
            try change()
            try execute("COMMIT")
        } catch {
            try? execute("ROLLBACK")
            throw error
        }
    }

    func remove(_ path: String) throws {
        try run("DELETE FROM moments WHERE path=?", [path])
        try run("DELETE FROM mediaDone WHERE path=?", [path])
        try run("DELETE FROM words WHERE rowid=(SELECT rowid FROM files WHERE path=?)", [path])
        try run("DELETE FROM files WHERE path=?", [path])
    }

    /// Without a body, the text is still to be read. Its size is stored below zero, so every scan,
    /// also by an older version, takes the file for a changed one and reads it again.
    func save(_ item: FileItem, body: String?) throws {
        try remove(item.id)
        let size = body == nil ? -1 - item.size : item.size
        try run(
            "INSERT INTO files(path,kind,modified,size,used) VALUES(?,?,?,?,?)",
            [item.id, item.kind, String(item.modified), String(size), String(item.used)])
        // Keep searchable words, without a verbatim document copy or its original word order.
        let terms = Self.terms(body ?? "")
        try run(
            "INSERT INTO words(rowid,name,terms) VALUES(last_insert_rowid(),?,?)",
            [item.url.lastPathComponent, terms])
    }

    private static func terms(_ body: String) -> String {
        Set(FileQuery.words(body)).sorted().joined(separator: " ")
    }

    /// Files whose text is still to be read.
    func unread() throws -> [FileItem] {
        var items: [FileItem] = []
        try run("SELECT path,kind,modified,size,used FROM files WHERE size<0") { items.append(Self.item($0)) }
        return items
    }

    func saveText(_ body: String, for item: FileItem) throws {
        try transaction {
            try run(
                "UPDATE words SET terms=?1 WHERE rowid=(SELECT rowid FROM files WHERE path=?2)",
                [Self.terms(body), item.id])
            try run("UPDATE files SET size=?1 WHERE path=?2", [String(item.size), item.id])
        }
    }

    func revision() throws -> String? {
        var version: String?
        try run("SELECT revision FROM model") { version = String(cString: sqlite3_column_text($0, 0)) }
        return version
    }

    func resetVectors(to version: String) throws {
        try transaction {
            try execute("DELETE FROM moments")
            try execute("DELETE FROM mediaDone")
            try execute("DELETE FROM model")
            try run("INSERT INTO model VALUES(?)", [version])
            try execute("UPDATE files SET vector=NULL WHERE vector IS NOT NULL")
        }
    }

    func updateUsage(_ path: String, _ date: Double) throws {
        try run("UPDATE files SET used=? WHERE path=?", [String(date), path])
    }

    func updateModified(_ path: String, _ date: Double) throws {
        try run("UPDATE files SET modified=? WHERE path=?", [String(date), path])
    }

    func saveVector(_ values: [Float], for item: FileItem) throws {
        try run("UPDATE files SET vector=?2 WHERE path=?1", [item.id], vector: values)
    }

    func saveMoment(_ moment: MediaMoment, vector: [Float], for item: FileItem) throws {
        guard !vector.isEmpty, vector.allSatisfy(\.isFinite) else { throw Failure.storage }
        try run(
            "INSERT OR REPLACE INTO moments(path,track,seconds,vector) VALUES(?,?,?,?)",
            [item.id, moment.track.rawValue, String(moment.seconds)], vector: vector)
    }

    func lastSecond(_ track: MediaMoment.Track, for item: FileItem) throws -> Int? {
        var second: Int?
        try run(
            "SELECT seconds FROM moments WHERE path=? AND track=? ORDER BY seconds DESC LIMIT 1",
            [item.id, track.rawValue]
        ) { second = Int(sqlite3_column_int64($0, 0)) }
        return second
    }

    func finishMedia(_ item: FileItem) throws {
        try run("INSERT OR IGNORE INTO mediaDone(path) VALUES(?)", [item.id])
    }

    func count() throws -> Int {
        var total = 0
        try run("SELECT count(*) FROM files") { total = Int(sqlite3_column_int64($0, 0)) }
        return total
    }

    func kind(at url: URL) throws -> String? {
        var kind: String?
        try run("SELECT kind FROM files WHERE path=?", [url.path]) {
            kind = String(cString: sqlite3_column_text($0, 0))
        }
        return kind
    }

    /// The newest date of a project's own files, leaving out projects nested inside it.
    func latestDate(in project: URL) throws -> Double? {
        // Binary ordering again: "/" to "0" covers exactly one folder's descendants.
        var nested: [String] = []
        try run(
            "SELECT path FROM files WHERE path>=? AND path<? AND kind='project' ORDER BY path||'/'",
            [project.path + "/", project.path + "0"]
        ) { nested.append(String(cString: sqlite3_column_text($0, 0))) }
        var latest: Double?
        func include(_ start: String, _ end: String) throws {
            try run(
                """
                SELECT max(max(modified,used)) FROM files
                WHERE path>=? AND path<? AND kind NOT IN ('folder','project')
                """, [start, end]
            ) {
                guard sqlite3_column_type($0, 0) != SQLITE_NULL else { return }
                latest = max(latest ?? -.infinity, sqlite3_column_double($0, 0))
            }
        }
        var start = project.path + "/"
        for path in nested {
            // Already skipped along with the project around it.
            if (path + "/").utf8.lexicographicallyPrecedes(start.utf8) { continue }
            try include(start, path + "/")
            start = path + "0"
        }
        try include(start, project.path + "0")
        return latest
    }

    enum Selection {
        case all, tree(URL), photos
    }

    func read(_ selection: Selection = .all, _ visit: (FileItem, Bool) -> Void) throws {
        var sql = "SELECT path,kind,modified,size,used,vector IS NOT NULL OR path IN mediaDone FROM files"
        var bounds: [String] = []
        switch selection {
        case .all: break
        case .photos:
            sql += " WHERE path GLOB 'morse-photo:*'"
        case .tree(let root):
            // The path index uses binary ordering. "0" immediately follows "/", so the range
            // covers descendants only, even with wildcard characters or similarly named siblings.
            sql += " WHERE path=? OR (path>=? AND path<?)"
            bounds = [root.path, root.path + "/", root.path + "0"]
        }
        try run(sql, bounds) {
            visit(Self.item($0, storedSize: true), sqlite3_column_int($0, 5) != 0)
        }
    }

    /// The stored size of an unread file matches nothing on disk. Only a scan wants to see that.
    private static func item(_ s: OpaquePointer, storedSize: Bool = false) -> FileItem {
        let kind = String(cString: sqlite3_column_text(s, 1))
        let key = String(cString: sqlite3_column_text(s, 0))
        let photo = key.hasPrefix("morse-photo:") ? URL(string: key) : nil
        let size = Int(sqlite3_column_int64(s, 3))
        return FileItem(
            url: photo ?? URL(fileURLWithPath: key, isDirectory: kind == "folder" || kind == "project"),
            kind: kind, modified: sqlite3_column_double(s, 2), size: storedSize || size >= 0 ? size : -1 - size,
            used: sqlite3_column_double(s, 4))
    }

    private static func similarity(_ row: OpaquePointer, _ query: [Float]) -> Float? {
        guard let data = sqlite3_column_blob(row, 5),
            sqlite3_column_bytes(row, 5) == query.count * MemoryLayout<Float>.stride
        else { return nil }
        // SQLite may return unaligned bytes. Consume each vector before advancing the statement.
        let values = UnsafeRawBufferPointer(start: data, count: query.count * 4)
        var score: Float = 0
        query.withUnsafeBytes { q in
            var sum = SIMD16<Float>.zero
            var i = 0
            while i + 16 <= query.count {
                sum +=
                    q.loadUnaligned(fromByteOffset: i * 4, as: SIMD16<Float>.self)
                    * values.loadUnaligned(fromByteOffset: i * 4, as: SIMD16<Float>.self)
                i += 16
            }
            score = sum.sum()
            while i < query.count {
                score += query[i] * values.loadUnaligned(fromByteOffset: i * 4, as: Float.self)
                i += 1
            }
        }
        return score.isFinite ? score : nil
    }

    /// Collapse all shots and audio windows into a single best moment per file.
    private func mediaMatches(_ query: FileQuery, vector: [Float]) throws -> [String: (FileItem, Float)] {
        let explicit = query.mediaOnly
        guard explicit || query.kind == nil || query.kind == "file" else { return [:] }
        var found: [String: (FileItem, Float)] = [:]
        try run(
            """
            SELECT files.path, kind, modified, size, used, moments.vector, track, seconds
            FROM moments JOIN files ON files.path=moments.path
            """
        ) { row in
            guard let score = Self.similarity(row, vector),
                let track = MediaMoment.Track(rawValue: String(cString: sqlite3_column_text(row, 6))),
                score >= (explicit ? (track == .sound ? 0.40 : 0.50) : 0.60)
            else { return }
            var item = Self.item(row)
            guard query.accepts(item) else { return }
            let seconds = Int(sqlite3_column_int64(row, 7))
            if let prior = found[item.id],
                prior.1 > score || (prior.1 == score && (prior.0.moment?.seconds ?? 0) <= seconds)
            {
                return
            }
            item.moment = MediaMoment(track: track, seconds: seconds)
            found[item.id] = (item, score)
        }
        return found
    }

    func matches(_ query: FileQuery, vector: [Float]?, scope: FileScope, photos: (any PhotoLibrary)?) throws
        -> [FileItem]
    {
        var ranked: [String: (FileItem, Float)] = [:]
        let terms = query.terms
        if !terms.isEmpty {
            // Only alphanumeric tokens enter MATCH. A spoken quote or operator is never SQL.
            let match = terms.prefix(24).map { "\"" + $0 + "\"*" }.joined(separator: " AND ")
            try run(
                """
                SELECT path,kind,modified,size,used,bm25(words,8,1) FROM files JOIN words ON files.rowid=words.rowid
                WHERE words MATCH ?
                """, [match]
            ) { row in
                let item = Self.item(row)
                guard query.accepts(item) else { return }
                let name = FileQuery.words(item.url.deletingPathExtension().lastPathComponent)
                let exact: Float = name == terms ? 3 : terms.allSatisfy(name.contains) ? 2 : 1
                ranked[item.id] = (item, exact + min(0.9, Float(-sqlite3_column_double(row, 5)) / 100))
            }
        }
        if terms.isEmpty || (vector != nil && !query.mediaOnly) {
            let sql =
                "SELECT path,kind,modified,size,used,"
                + (terms.isEmpty ? "NULL FROM files" : "vector FROM files WHERE vector IS NOT NULL")
            // Cross-modal cosine scores have a different range from text-to-text matches.
            // Limit visual suggestions to images close to the best eligible match.
            let visual = query.kind == "image" || query.kind == "screenshot"
            let imageFloor: Float = visual ? 0.50 : 0.60
            var images: [(FileItem, Float)] = []
            try run(sql) { row in
                var score: Float = 0
                if let vector, !terms.isEmpty {
                    guard let similarity = Self.similarity(row, vector), similarity >= imageFloor else { return }
                    score = similarity
                }
                let item = Self.item(row)
                guard query.accepts(item), ranked[item.id] == nil else { return }
                if item.isImage && !terms.isEmpty {
                    images.append((item, score))
                } else if terms.isEmpty || score >= 0.70 {
                    ranked[item.id] = (item, score)
                }
            }
            if let best = images.lazy.map(\.1).max() {
                for (item, score) in images where score >= best - 0.05 { ranked[item.id] = (item, score) }
            }
        }
        if let vector, !terms.isEmpty {
            let media = try mediaMatches(query, vector: vector)
            let best = media.values.map(\.1).max() ?? 0
            for (id, match) in media where match.1 >= best - 0.05 || ranked[id] != nil {
                ranked[id] = (match.0, ranked[id]?.1 ?? match.1)
            }
        }
        let ordered = ranked.values.sorted {
            if $0.1 != $1.1 { return $0.1 > $1.1 }
            if $0.0.date != $1.0.date { return $0.0.date > $1.0.date }
            return $0.0.id < $1.0.id
        }
        return Array(
            ordered.lazy.map { $0.0 }.filter { item in
                item.isPhoto ? scope.photos == true && photos?.current(item) == true : scope.valid(item.url)
            }.prefix(30))
    }
}
