import Foundation

/// Local embedding provider. The model can be absent or added after the first pass.
public struct FileEncoder: Sendable {
    let revision: String
    let documents: @Sendable ([String]) async throws -> [[Float]]
    let image: (@Sendable (FileImage) async throws -> [Float])?
    let audio: (@Sendable ([Float]) async throws -> [Float])?
    let query: @Sendable (String) async throws -> [Float]

    public init(
        revision: String, documents: @escaping @Sendable ([String]) async throws -> [[Float]],
        query: @escaping @Sendable (String) async throws -> [Float],
        image: (@Sendable (FileImage) async throws -> [Float])? = nil,
        audio: (@Sendable ([Float]) async throws -> [Float])? = nil
    ) {
        self.revision = revision
        self.documents = documents
        self.query = query
        self.image = image
        self.audio = audio
    }
}

actor FileIndex {
    let directory: URL
    let photos: (any PhotoLibrary)?
    private var reconciledScope: FileScope?
    /// Projects read only in part since their last whole scan. A change macOS never reported could
    /// still be missing from them, so LocalFiles scans them whole later.
    private(set) var unchecked: Set<URL> = []

    /// Also true at launch, when an earlier run may have stopped before reading them all.
    private var screenshotsWaiting = true

    init(directory: URL, photos: (any PhotoLibrary)?) {
        self.directory = directory
        self.photos = photos
    }

    func clear() throws {
        reconciledScope = nil
        unchecked = []
        for name in ["Files.sqlite", "Files.sqlite-journal", "Files.sqlite-wal", "Files.sqlite-shm"] {
            let file = directory.appending(path: name)
            if FileManager.default.fileExists(atPath: file.path) { try FileManager.default.removeItem(at: file) }
        }
    }

    func search(_ text: String, scope: FileScope, encoder: FileEncoder?) async throws -> [FileItem] {
        let query = FileQuery(text)
        let vector = query.terms.isEmpty ? nil : try? await encoder?.query(query.terms.joined(separator: " "))
        try Task.checkCancellation()
        let db = try FileDatabase(directory: directory)
        let current = try db.revision() == encoder?.revision
        return try db.matches(query, vector: current ? vector : nil, scope: scope, photos: photos)
    }

    /// Commit small batches, so a pause or quit preserves progress. Exact search works even
    /// before the optional embedding pass finishes.
    func scan(
        _ scope: FileScope, encoder: FileEncoder?, events: Set<URL> = [], photosOnly: Bool,
        report: @Sendable (LocalFiles.Status) async -> Void
    )
        async throws
    {
        try Task.checkCancellation()
        if scope.isEmpty {
            try clear()
            await report(.empty)
            return
        }
        let db = try FileDatabase(directory: directory)
        if let encoder, try db.revision() != encoder.revision {
            try db.resetVectors(to: encoder.revision)
        }
        let includePhotos = scope.photos == true && photos?.authorized == true
        var effectiveScope = scope
        effectiveScope.photos = includePhotos
        let targets = try photosOnly ? [] : Self.changedRoots(events, scope: scope, db: db)
        let roots = targets.map(\.folder)
        unchecked.formUnion(targets.compactMap(\.outermost))
        var previous: [String: (FileItem, Bool)] = [:]
        let partial = photosOnly || !events.isEmpty
        let untouched: Int
        if partial, !scope.paused, reconciledScope == effectiveScope {
            let selections: [FileDatabase.Selection] = photosOnly ? [.photos] : roots.map { .tree($0) }
            for selection in selections {
                try db.read(selection) { previous[$0.id] = ($0, $1) }
            }
            untouched = try db.count() - previous.count
        } else {
            // Reconcile the entire store after a restart, selection change or Photos revocation.
            try db.read { previous[$0.id] = ($0, $1) }
            let removed = previous.compactMap { key, row -> String? in
                let allowed = row.0.isPhoto ? includePhotos : scope.allows(row.0.url)
                return allowed ? nil : key
            }
            try db.transaction {
                for path in removed {
                    try db.remove(path)
                    previous[path] = nil
                }
            }
            reconciledScope = effectiveScope
            if scope.paused {
                await report(.paused(previous.count))
                return
            }
            let before = previous.count
            if partial {
                previous = previous.filter { _, entry in
                    entry.0.isPhoto ? photosOnly : roots.contains { FileScope.contains($0, entry.0.url) }
                }
            }
            untouched = before - previous.count
        }
        var scanned: Set<String> = []
        var pending: [FileItem] = []
        var pictures: [FileItem] = []
        var media: [FileItem] = []
        var changes: [(FileItem, String?)] = []
        var projects: [String: Double] = [:]
        // Projects that contain a scanned folder, but weren't scanned themselves.
        var outer: Set<URL> = []
        var unavailable = false
        for (root, project, _) in targets {
            try Task.checkCancellation()
            guard scope.onSelectedVolume(root) else {
                // Keep offline entries for the approved drive. Search revalidates the volume before display.
                previous = previous.filter { !FileScope.contains(root, $0.value.0.url) }
                unavailable = true
                continue
            }
            if let project { outer.insert(project) }
            guard scope.valid(root), FileTree.attributes(root)?.isDirectory == true,
                let files = FileManager.default.enumerator(
                    at: root, includingPropertiesForKeys: Array(FileTree.keys),
                    options: [.skipsHiddenFiles, .skipsPackageDescendants],
                    errorHandler: { _, _ in
                        unavailable = true; return true
                    })
            else { unavailable = true; continue }
            var next: URL? = root
            while let url = next {
                try Task.checkCancellation()
                defer { next = (files.nextObject() as? URL)?.standardizedFileURL }
                guard scope.allows(url), let values = FileTree.attributes(url), url == root || values.isVolume != true
                else {
                    if url != root && url.hasDirectoryPath { files.skipDescendants() }
                    continue
                }
                let item = FileTree.item(url, values)
                guard scanned.insert(url.path).inserted else { continue }
                if item.kind == "project" { projects[item.id] = item.used }
                if !item.isFolder && !projects.isEmpty {
                    var parent = url.deletingLastPathComponent()
                    while FileScope.contains(root, parent) {
                        if let date = projects[parent.path] {
                            projects[parent.path] = max(date, item.date)
                            break
                        }
                        parent.deleteLastPathComponent()
                    }
                }
                let before = previous.removeValue(forKey: item.id)
                let changed =
                    before?.0.kind != item.kind || before?.0.size != item.size || before?.0.modified != item.modified
                if !changed, item.kind != "project", before?.0.used != item.used {
                    try db.updateUsage(item.id, item.used)
                }
                if changed {
                    // Reading a screenshot is slow, so every name goes first.
                    let later = item.kind == "screenshot"
                    if later { screenshotsWaiting = true }
                    changes.append((item, later ? nil : FileTree.text(item, in: scope)))
                }
                if let encoder, item.kind != "file", changed || before?.1 != true {
                    if item.isMedia {
                        media.append(item)
                    } else if item.isImage {
                        if encoder.image != nil && item.size <= FileImage.byteLimit { pictures.append(item) }
                    } else {
                        pending.append(item)
                    }
                }
                if scanned.count.isMultiple(of: 64) {
                    try flush(changes, db)
                    changes.removeAll(keepingCapacity: true)
                    await report(.scanning(scanned.count))
                }
            }
        }
        if events.isEmpty, includePhotos, let photos {
            try flush(changes, db)
            changes.removeAll(keepingCapacity: true)
            for item in try await photos.items() {
                try Task.checkCancellation()
                let old = previous[item.id]
                let changed = old?.0 != item
                if changed {
                    // A cloud-only screenshot may become readable later without an edit.
                    // Retry on the next scan and discard any previous version in the meantime.
                    let text: String
                    if item.kind == "screenshot" {
                        guard let words = await FileImage.screenshotText(item, in: scope, photos: photos)
                        else { continue }
                        text = words
                    } else {
                        text = ""
                    }
                    changes.append((item, text))
                }
                previous[item.id] = nil
                if let encoder, changed || old?.1 != true {
                    if item.isMedia { media.append(item) } else if encoder.image != nil { pictures.append(item) }
                }
                scanned.insert(item.id)
                if scanned.count.isMultiple(of: 64) {
                    try flush(changes, db)
                    changes.removeAll(keepingCapacity: true)
                    await report(.scanning(scanned.count))
                }
            }
        }
        try flush(changes, db)
        try db.transaction {
            for (path, date) in projects { try db.updateUsage(path, date) }
            for path in previous.keys { try db.remove(path) }
            for project in outer {
                let latest = try db.latestDate(in: project) ?? 0
                try db.updateUsage(project.path, max(FileTree.used(project), latest))
            }
        }
        if events.isEmpty && !photosOnly {
            unchecked = []
        } else {
            unchecked = unchecked.filter { project in !roots.contains { FileScope.contains($0, project) } }
        }
        let total = scanned.count + untouched
        if try await !readScreenshots(scope, db, report: { await report(.scanning(total)) }) { unavailable = true }
        let work = pending.count + pictures.count
        if let encoder, work > 0 {
            for start in stride(from: 0, to: pending.count, by: 8) {
                try Task.checkCancellation()
                let batch = pending[start...].prefix(8).filter { scope.valid($0.url) }
                guard !batch.isEmpty else { continue }
                await report(.embedding(start, work))
                let texts = batch.map { item in
                    let content = FileTree.text(item, in: scope)
                    return item.url.lastPathComponent + " " + item.kind + " " + content.prefix(512)
                }
                let vectors: [[Float]]
                do {
                    vectors = try await encoder.documents(texts)
                } catch {
                    try Task.checkCancellation()
                    await report(.keywords(total))
                    return
                }
                try Task.checkCancellation()
                guard vectors.count == batch.count else { throw FileDatabase.Failure.storage }
                try db.transaction {
                    for (item, values) in zip(batch, vectors) { try db.saveVector(values, for: item) }
                }
            }
            // Text becomes searchable first. Decode and encode just one image at a time.
            if let encode = encoder.image {
                var failed = false
                for (i, item) in pictures.enumerated() {
                    try Task.checkCancellation()
                    await report(.embedding(pending.count + i, work))
                    let image =
                        item.isPhoto
                        ? await photos?.image(item, maxSide: 1536)
                        : await FileImage.read(item, in: scope, maxSide: 1536)
                    guard let image else { continue }
                    let vector: [Float]
                    do {
                        vector = try await encode(image)
                    } catch {
                        try Task.checkCancellation()
                        failed = true
                        continue
                    }
                    try Task.checkCancellation()
                    try db.saveVector(vector, for: item)
                }
                if failed { await report(.keywords(total)); return }
            }
        }
        #if os(macOS)
            if let encoder {
                let mediaCount = media.count
                for (i, item) in media.enumerated() {
                    try Task.checkCancellation()
                    do {
                        try await indexMedia(item, scope: scope, db: db, encoder: encoder) { percent in
                            await report(.media(i + 1, mediaCount, percent))
                        }
                    } catch is FileDatabase.Failure {
                        throw FileDatabase.Failure.storage
                    } catch {
                        try Task.checkCancellation()
                        unavailable = true
                    }
                }
            }
        #endif
        await report(unavailable ? .incomplete(total) : .ready(total))
    }

    /// The folders to scan, each with the nearest and outermost projects that contain it. The nearest
    /// one's activity date depends on the folder, but its other files don't need a scan. Only enter
    /// directories an earlier scan actually visited. Missing directories need their parent.
    private static func changedRoots(_ events: Set<URL>, scope: FileScope, db: FileDatabase) throws
        -> [(folder: URL, project: URL?, outermost: URL?)]
    {
        // A URL kept between scans also keeps its first dates, so make new ones.
        let folders = scope.folders.map { URL(fileURLWithPath: $0.path, isDirectory: true) }
        if events.isEmpty { return folders.map { ($0, nil, nil) } }
        var roots: [(folder: URL, project: URL?, outermost: URL?)] = []
        for event in events {
            guard let root = folders.first(where: { FileScope.contains($0, event) }) else { continue }
            var target = root
            var project: URL?
            var outermost: URL?
            let components = event.pathComponents.dropFirst(root.pathComponents.count)
            for part in components {
                let child = target.appending(path: part, directoryHint: .isDirectory)
                let isProject = FileTree.isProject(target)
                guard let kind = try db.kind(at: child), kind == "folder" || kind == "project", scope.valid(child),
                    FileTree.attributes(child)?.isDirectory == true,
                    // A folder that became a project, or stopped being one, changes who owns its files.
                    try isProject == (db.kind(at: target) == "project")
                else { break }
                if isProject {
                    project = target
                    outermost = outermost ?? target
                }
                target = child
            }
            if roots.contains(where: { FileScope.contains($0.folder, target) }) { continue }
            roots.removeAll { FileScope.contains(target, $0.folder) }
            roots.append((target, project, outermost))
        }
        return roots
    }

    /// Read one screenshot at a time and save its words at once, so a pause or quit loses nothing.
    /// Returns false when some are on a drive that isn't connected. Those keep waiting.
    private func readScreenshots(_ scope: FileScope, _ db: FileDatabase, report: () async -> Void) async throws
        -> Bool
    {
        guard screenshotsWaiting else { return true }
        var complete = true
        for item in try db.unread() {
            await report()
            try Task.checkCancellation()
            let text = await FileImage.screenshotText(item, in: scope, photos: nil)
            try Task.checkCancellation()
            // Unreadable pictures count as read, unless their drive is gone.
            let folder = scope.folders.first { FileScope.contains($0, item.url) }
            guard text != nil || folder.map(scope.onSelectedVolume) == true else { complete = false; continue }
            try db.saveText(text ?? "", for: item)
        }
        screenshotsWaiting = !complete
        return complete
    }

    private func flush(_ changes: [(FileItem, String?)], _ db: FileDatabase) throws {
        guard !changes.isEmpty else { return }
        try db.transaction {
            for (item, text) in changes { try db.save(item, body: text) }
        }
    }
}
