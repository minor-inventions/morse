import Foundation
import SQLite3

/// A stored file before its URL is built. A search can match every file but shows at most 30,
/// so ranking uses these and only the best become a `FileItem`.
struct FileRow {
    let id: String
    let kind: String
    let modified: Double
    let size: Int
    let used: Double
    let isPhoto: Bool
    var moment: MediaMoment?

    var isFolder: Bool { kind == "folder" || kind == "project" }
    var isImage: Bool { kind == "image" || kind == "screenshot" }
    var isMedia: Bool { kind == "video" || kind == "audio" }
    var date: Double { isPhoto ? used : max(modified, used) }

    var item: FileItem {
        let photo = isPhoto ? URL(string: id) : nil
        return FileItem(
            moment: moment, url: photo ?? URL(fileURLWithPath: id, isDirectory: isFolder), kind: kind,
            modified: modified, size: size, used: used)
    }

    /// The filename without its extension, exactly as URL reports it. Plain names skip building one.
    var name: String {
        if !isPhoto, !isFolder {
            let part = id.utf8.lastIndex(of: UInt8(ascii: "/")).map { id.utf8[id.utf8.index(after: $0)...] }
            if let part, part.first != UInt8(ascii: "."), let dot = part.lastIndex(of: UInt8(ascii: ".")),
                part.allSatisfy({ 32..<127 ~= $0 })
            {
                let suffix = part[part.index(after: dot)...]
                if !suffix.isEmpty, suffix.allSatisfy(FileQuery.isWord) {
                    return String(decoding: part[..<dot], as: UTF8.self)
                }
            }
        }
        return item.url.deletingPathExtension().lastPathComponent
    }
}

extension FileRow {
    /// Reads path, kind, modified, size and used from the first five columns. The stored size of an
    /// unread file matches nothing on disk. Only a scan wants to see that.
    init(_ s: OpaquePointer, storedSize: Bool = false) {
        id = String(cString: sqlite3_column_text(s, 0))
        kind = String(cString: sqlite3_column_text(s, 1))
        modified = sqlite3_column_double(s, 2)
        let stored = Int(sqlite3_column_int64(s, 3))
        size = storedSize || stored >= 0 ? stored : -1 - stored
        used = sqlite3_column_double(s, 4)
        isPhoto = id.utf8.starts(with: "morse-photo:".utf8)
    }
}

/// Every match with its score, one per file. Best first: score, then date, then path.
struct FileRanking {
    private var places: [String: Int] = [:]
    private var rows: [(row: FileRow, score: Float)] = []

    /// Setting a file's score again replaces its earlier match.
    mutating func set(_ row: FileRow, _ score: Float) {
        if let place = places[row.id] {
            rows[place] = (row, score)
        } else {
            places[row.id] = rows.count
            rows.append((row, score))
        }
    }

    func score(_ id: String) -> Float? { places[id].map { rows[$0].score } }

    /// The best files that pass `keep`. A heap orders only as many as it takes to find them,
    /// so files that have since moved or gone offline never hide the ones behind them.
    consuming func best(_ limit: Int, where keep: (FileItem) -> Bool) -> [FileItem] {
        var heap = rows
        rows = []
        for i in stride(from: heap.count / 2 - 1, through: 0, by: -1) { Self.sink(i, &heap) }
        var found: [FileItem] = []
        while found.count < limit, !heap.isEmpty {
            heap.swapAt(0, heap.count - 1)
            let item = heap.removeLast().row.item
            Self.sink(0, &heap)
            if keep(item) { found.append(item) }
        }
        return found
    }

    private static func sink(_ start: Int, _ heap: inout [(row: FileRow, score: Float)]) {
        var parent = start
        while true {
            var child = parent * 2 + 1
            guard child < heap.count else { return }
            if child + 1 < heap.count, precedes(heap[child + 1], heap[child]) { child += 1 }
            guard precedes(heap[child], heap[parent]) else { return }
            heap.swapAt(parent, child)
            parent = child
        }
    }

    private static func precedes(_ a: (row: FileRow, score: Float), _ b: (row: FileRow, score: Float)) -> Bool {
        if a.score != b.score { return a.score > b.score }
        let dates = (a.row.date, b.row.date)
        if dates.0 != dates.1 { return dates.0 > dates.1 }
        return a.row.id < b.row.id
    }
}
