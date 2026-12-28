import Foundation

/// What a walk of the folders found. Names and text are already saved; the listed files need vectors.
struct FileFindings {
    var texts: [FileItem] = []
    var pictures: [FileItem] = []
    var media: [FileItem] = []
    /// Files whose rows were replaced or removed.
    var touched: Set<String> = []
    var total = 0
    var unavailable = false

    var needsVectors: Bool { !(texts.isEmpty && pictures.isEmpty && media.isEmpty) }

    mutating func keep(_ wanted: (FileItem) -> Bool) {
        texts = texts.filter(wanted)
        pictures = pictures.filter(wanted)
        media = media.filter(wanted)
    }
}

/// The slow part of a scan. It works in rounds: files that change meanwhile get their names and text
/// saved at once, then wait for the next round, so constant saves can't hold up what was found first.
/// Only the index actor uses it.
final class FileBacklog {
    let scope: FileScope
    let db: FileDatabase
    let encoder: FileEncoder
    var waiting: FileFindings
    /// Changed or removed since this round began, so the round's copy is out of date.
    var outdated: Set<String> = []
    var nextLook = ContinuousClock.now

    init(_ found: FileFindings, scope: FileScope, db: FileDatabase, encoder: FileEncoder) {
        waiting = found
        self.scope = scope
        self.db = db
        self.encoder = encoder
    }

    func startRound() -> FileFindings {
        let round = waiting
        waiting.keep { _ in false }
        outdated = []
        return round
    }

    func add(_ found: FileFindings) {
        outdated.formUnion(found.touched)
        waiting.keep { !found.touched.contains($0.id) }
        // The rest of a changed folder is in the backlog already.
        waiting.texts += found.texts.filter { found.touched.contains($0.id) }
        waiting.pictures += found.pictures.filter { found.touched.contains($0.id) }
        waiting.media += found.media.filter { found.touched.contains($0.id) }
        waiting.total = found.total
        waiting.unavailable = waiting.unavailable || found.unavailable
    }
}

extension FileIndex {
    /// Save changed files before going on. After a slow walk, wait nine times as long as it took,
    /// so changes take at most a tenth of the time however often they come.
    private func letChangesIn(
        _ backlog: FileBacklog, _ changes: @Sendable () async -> Set<URL>,
        report: @Sendable (LocalFiles.Status) async -> Void
    ) async throws {
        let start = ContinuousClock.now
        guard start >= backlog.nextLook else { return }
        let events = await changes()
        guard !events.isEmpty,
            let found = try await walk(
                backlog.scope, db: backlog.db, encoder: backlog.encoder, events: events, photosOnly: false,
                report: report)
        else { return }
        backlog.add(found)
        let end = ContinuousClock.now
        backlog.nextLook = end + max(changesApart, (end - start) * 9)
    }

    func finish(
        _ backlog: FileBacklog, changes: @Sendable () async -> Set<URL>,
        report: @Sendable (LocalFiles.Status) async -> Void
    ) async throws {
        let (scope, db, encoder) = (backlog.scope, backlog.db, backlog.encoder)
        try await letChangesIn(backlog, changes, report: report)
        while backlog.waiting.needsVectors {
            let round = backlog.startRound()
            let work = round.texts.count + round.pictures.count
            for start in stride(from: 0, to: round.texts.count, by: 8) {
                try Task.checkCancellation()
                try await letChangesIn(backlog, changes, report: report)
                let batch = round.texts[start...].prefix(8).filter {
                    !backlog.outdated.contains($0.id) && scope.valid($0.url)
                }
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
                    await report(.keywords(backlog.waiting.total))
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
                for (i, item) in round.pictures.enumerated() {
                    try Task.checkCancellation()
                    try await letChangesIn(backlog, changes, report: report)
                    if backlog.outdated.contains(item.id) { continue }
                    await report(.embedding(round.texts.count + i, work))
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
                if failed { await report(.keywords(backlog.waiting.total)); return }
            }
            #if os(macOS)
                for (i, item) in round.media.enumerated() {
                    try Task.checkCancellation()
                    try await letChangesIn(backlog, changes, report: report)
                    if backlog.outdated.contains(item.id) { continue }
                    var shown = -1
                    do {
                        try await indexMedia(item, scope: scope, db: db, encoder: encoder) { percent in
                            try await letChangesIn(backlog, changes, report: report)
                            // Its row and moments are gone. Going on would mix two versions of the file.
                            if backlog.outdated.contains(item.id) { throw MediaError.outdated }
                            if percent != shown { await report(.media(i + 1, round.media.count, percent)) }
                            shown = percent
                        }
                    } catch MediaError.outdated {
                        continue
                    } catch is FileDatabase.Failure {
                        throw FileDatabase.Failure.storage
                    } catch {
                        try Task.checkCancellation()
                        backlog.waiting.unavailable = true
                    }
                }
            #endif
        }
        let total = backlog.waiting.total
        // Screenshots saved meanwhile.
        if try await !readScreenshots(scope, db, report: { await report(.scanning(total)) }) {
            backlog.waiting.unavailable = true
        }
        await report(backlog.waiting.unavailable ? .incomplete(total) : .ready(total))
    }
}
