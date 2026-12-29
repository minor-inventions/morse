import Foundation
import Synchronization

#if os(macOS)
    import AppKit
    import CoreServices
    import PDFKit
#endif

public struct FileItem: Identifiable, Sendable, Equatable {
    public internal(set) var moment: MediaMoment? = nil
    public var isMedia: Bool { kind == "video" || kind == "audio" }
    public var id: String { isPhoto ? url.absoluteString : url.path }
    public let url: URL
    public let kind: String
    public let modified: Double
    let size: Int
    let used: Double
    public var isFolder: Bool { kind == "folder" || kind == "project" }
    var date: Double { isPhoto ? used : max(modified, used) }
}

struct FileScope: Codable, Sendable, Equatable {
    var folders: [URL] = []
    var exclusions: [URL] = []
    var paused = false
    // A missing switch preserves previously approved folders, including paused ones.
    var enabled: Bool?
    var projects: [URL]?
    // Absent in selections saved before Photos support.
    var photos: Bool?
    var isEmpty: Bool { folders.isEmpty && photos != true }

    // A replacement drive can mount at the exact path the user approved.
    var volumes: [String: String]?

    static func volume(_ url: URL) -> String? {
        #if os(macOS)
            guard
                let values = try? URL(fileURLWithPath: url.path, isDirectory: url.hasDirectoryPath)
                    .resourceValues(forKeys: [.volumeIsLocalKey, .volumeIsInternalKey, .volumeUUIDStringKey]),
                values.volumeIsLocal == true
            else { return nil }
            if values.volumeIsInternal == true { return "internal" }
            guard let id = values.volumeUUIDString, !id.isEmpty else { return nil }
            return id
        #else
            return url.isFileURL ? "internal" : nil
        #endif
    }

    mutating func bindVolumes() -> Bool {
        var ids: [String: String] = [:]
        for folder in folders {
            guard let id = volumes?[folder.path] ?? Self.volume(folder) else { return false }
            ids[folder.path] = id
        }
        volumes = ids
        return true
    }

    func onSelectedVolume(_ url: URL) -> Bool {
        guard let root = folders.first(where: { Self.contains($0, url) }) else { return false }
        return Self.volume(url) == (volumes?[root.path] ?? "internal")
    }

    static func folder(_ url: URL) -> URL? {
        let folder = url.standardizedFileURL.resolvingSymlinksInPath()
        guard folder.isFileURL, folder.path != "/", folder.path != FileManager.default.homeDirectoryForCurrentUser.path,
            volume(folder) != nil, FileTree.attributes(folder)?.isDirectory == true,
            !folder.pathComponents.contains(where: skip)
        else { return nil }
        return folder
    }

    static func contains(_ root: URL, _ url: URL) -> Bool {
        url.path == root.path || url.path.hasPrefix(root.path + "/")
    }

    func allows(_ url: URL) -> Bool {
        folders.contains { Self.contains($0, url) } && !exclusions.contains { Self.contains($0, url) }
    }

    func valid(_ url: URL) -> Bool {
        guard url.isFileURL, allows(url), onSelectedVolume(url), url.standardizedFileURL.path == url.path,
            url.resolvingSymlinksInPath().path == url.path,
            !url.pathComponents.contains(where: Self.skip), FileManager.default.fileExists(atPath: url.path)
        else { return false }
        return true
    }

    static func skip(_ part: String) -> Bool {
        let name = part.lowercased()
        if name.hasPrefix(".") || name.hasSuffix(".app") || name.hasSuffix(".photoslibrary") { return true }
        if [
            "library", "system", "applications", "node_modules", "vendor", "build", "dist", "deriveddata", "pods",
            "cache", "caches", "target", "venv",
            "__pycache__", "keychains", "secrets", "credentials", "id_rsa", "id_ed25519", "id_dsa",
        ].contains(name) {
            return true
        }
        if name.contains("password") || name.contains("private key") || name.hasPrefix("credentials.")
            || name.hasPrefix("secrets.") || name.hasPrefix("id_ecdsa")
        {
            return true
        }
        return [
            "pem", "ppk", "p12", "pfx", "p8", "key", "cer", "crt", "kdbx", "keychain", "keychain-db", "mobileprovision",
            "env",
        ]
        .contains((name as NSString).pathExtension)
    }
}

enum FileTree {
    static let keys: Set<URLResourceKey> = [
        .isVolumeKey, .isSymbolicLinkKey, .isDirectoryKey, .isRegularFileKey, .isPackageKey, .isHiddenKey, .fileSizeKey,
        .contentModificationDateKey, .isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey,
    ]
    private static let markers = [".git", "Package.swift", "package.json", "pyproject.toml", "Cargo.toml", "go.mod"]
    private static let textTypes = ["txt", "md", "markdown", "rtf"]

    static func attributes(_ url: URL) -> URLResourceValues? {
        guard !FileScope.skip(url.lastPathComponent), let values = try? url.resourceValues(forKeys: keys),
            values.isHidden != true, values.isSymbolicLink != true, values.isPackage != true,
            values.isDirectory == true || values.isRegularFile == true
        else { return nil }
        #if os(macOS)
            if values.isUbiquitousItem == true && values.ubiquitousItemDownloadingStatus != .current { return nil }
        #endif
        return values
    }

    static func isProject(_ url: URL) -> Bool {
        markers.contains { FileManager.default.fileExists(atPath: url.appending(path: $0).path) }
    }

    static func used(_ url: URL) -> Double {
        #if os(macOS)
            if let metadata = MDItemCreateWithURL(nil, url as CFURL),
                let last = MDItemCopyAttribute(metadata, kMDItemLastUsedDate) as? Date
            {
                return last.timeIntervalSince1970
            }
        #endif
        return 0
    }

    /// Dates for many files, asking Spotlight about four at a time. Mostly this waits for its answers.
    /// MDItemsCopyAttributes is faster, but crashes the app if a file is deleted at the wrong moment.
    static func used(_ urls: [URL]) -> [Double] {
        #if os(macOS)
            let dates = Mutex([Double](repeating: 0, count: urls.count))
            let workers = min(4, urls.count)
            DispatchQueue.concurrentPerform(iterations: workers) { worker in
                for n in stride(from: worker, to: urls.count, by: workers) {
                    let date = autoreleasepool { used(urls[n]) }
                    dates.withLock { $0[n] = date }
                }
            }
            return dates.withLock { $0 }
        #else
            return urls.map { used($0) }
        #endif
    }

    static func item(_ url: URL, _ values: URLResourceValues, used date: Double? = nil) -> FileItem {
        let kind: String
        if values.isDirectory == true {
            kind = isProject(url) ? "project" : "folder"
        } else {
            let ext = url.pathExtension.lowercased()
            if ["mov", "mp4", "m4v"].contains(ext) {
                kind = "video"
            } else if ["m4a", "m4b", "wav", "mp3", "aiff", "aif", "aac", "caf", "flac"].contains(ext) {
                kind = "audio"
            } else if FileImage.extensions.contains(ext) {
                kind = FileImage.isScreenshot(url) ? "screenshot" : "image"
            } else {
                kind = ext == "pdf" ? "pdf" : textTypes.contains(ext) ? "document" : "file"
            }
        }
        return FileItem(
            url: url, kind: kind, modified: values.contentModificationDate?.timeIntervalSince1970 ?? 0,
            size: values.fileSize ?? 0, used: date ?? used(url))
    }

    /// Bounded text extraction. Don't run Quick Look, start other apps or follow links in documents.
    static func text(_ item: FileItem, in scope: FileScope) -> String {
        guard item.kind == "pdf" || item.kind == "document", scope.valid(item.url), item.size > 0 else { return "" }
        let url = item.url
        if item.kind == "pdf" {
            #if os(macOS)
                guard item.size <= 32 * 1024 * 1024, let pdf = PDFDocument(url: url), !pdf.isLocked else { return "" }
                var result = ""
                for number in 0..<min(pdf.pageCount, 20) {
                    if Task.isCancelled || result.utf8.count >= 64 * 1024 { break }
                    if let page = pdf.page(at: number)?.string { result += " " + page.prefix(65536) }
                }
                return String(result.prefix(65536))
            #else
                return ""
            #endif
        }
        guard let file = try? FileHandle(forReadingFrom: url) else { return "" }
        defer { try? file.close() }
        guard let data = try? file.read(upToCount: 65536) else { return "" }
        if url.pathExtension.lowercased() == "rtf" {
            #if os(macOS)
                return NSAttributedString(rtf: data, documentAttributes: nil)?.string ?? ""
            #else
                return ""
            #endif
        }
        return String(decoding: data, as: UTF8.self)
    }
}

/// The allowed items in one folder tree, parents first. Reads ahead in batches, so Spotlight
/// can answer for several files at once.
struct FileWalk {
    private let root: URL
    private let files: FileManager.DirectoryEnumerator
    private let scope: FileScope
    private var upcoming: URL?
    private var batch: ArraySlice<(url: URL, values: URLResourceValues, used: Double)> = []

    init(_ root: URL, _ files: FileManager.DirectoryEnumerator, _ scope: FileScope) {
        self.root = root
        self.files = files
        self.scope = scope
        upcoming = root
    }

    mutating func next() throws -> FileItem? {
        try Task.checkCancellation()
        if batch.isEmpty { try fill() }
        guard let file = batch.popFirst() else { return nil }
        return FileTree.item(file.url, file.values, used: file.used)
    }

    private mutating func fill() throws {
        var found: [(url: URL, values: URLResourceValues)] = []
        while found.count < 64, let url = upcoming {
            try Task.checkCancellation()
            if scope.allows(url), let values = FileTree.attributes(url), url == root || values.isVolume != true {
                found.append((url, values))
            } else if url != root && url.hasDirectoryPath {
                files.skipDescendants()
            }
            upcoming = (files.nextObject() as? URL)?.standardizedFileURL
        }
        batch = zip(found, FileTree.used(found.map(\.url))).map { ($0.url, $0.values, $1) }[...]
    }
}
