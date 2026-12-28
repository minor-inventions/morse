#if os(macOS)
    import Foundation
    import Synchronization
    import Testing

    @testable import MorseSearch

    /// Files saved while a long indexing backlog runs.
    @Suite struct FileBacklogTests {
        private let store = TestFolder()
        private var docs: URL {
            store.url.appending(path: "Docs", directoryHint: .isDirectory).resolvingSymlinksInPath()
        }

        private func scope() throws -> FileScope {
            var scope = FileScope(folders: [docs], enabled: true)
            let bound = scope.bindVolumes()
            try #require(bound)
            return scope
        }

        private static func vectors(_ texts: [String]) -> [[Float]] {
            texts.map { [Float($0.utf8.reduce(0) { $0 + Int($1) })] }
        }

        @Test("A note saved during a backlog is found before the backlog ends, and nothing is embedded twice")
        @MainActor func savedDuringBacklog() async throws {
            for n in 0..<80 { try store.write("Docs/Old/\(n).md", "old \(n)") }
            let calls = AsyncStream<Void>.makeStream()
            let turns = AsyncStream<Void>.makeStream()
            let embedded = Mutex<[String]>([])
            let files = LocalFiles(directory: store.url.appending(path: "Index"), photos: nil)
            files.useEncoder(
                FileEncoder(
                    revision: "test",
                    documents: { texts in
                        embedded.withLock { $0 += texts }
                        calls.continuation.yield()
                        for await _ in turns.stream { break }
                        return Self.vectors(texts)
                    }, query: { _ in [1] }))
            files.add(docs)
            var call = calls.stream.makeAsyncIterator()
            await call.next()
            try store.write("Docs/New/Note.md", "marigold")
            try ImageFixture.message.write("Docs/New/Screenshot.png", in: store)
            files.changed([docs])
            turns.continuation.yield()
            await call.next()
            #expect(try await files.search("marigold", byMeaning: false).map(\.url.lastPathComponent) == ["Note.md"])
            guard case .embedding = files.status else { Issue.record("still embedding: \(files.status)"); return }
            turns.continuation.finish()
            await files.wait()
            #expect(files.status == .ready(85))
            #expect(try await files.search("payment declined", byMeaning: false).count == 1, "read before ready")
            let texts = embedded.withLock { $0 }
            #expect(Set(texts).count == texts.count)
            #expect(texts.last == "Note.md document marigold", "what was found first goes first")
        }

        @Test("Constant saves can't keep a backlog from finishing, or rescan more than a tenth of the time")
        @MainActor func constantSaves() async throws {
            for n in 0..<400 { try store.write("Docs/Old/\(n).md", "old \(n)") }
            let embedded = Mutex<[String: Int]>([:])
            let files = LocalFiles(directory: store.url.appending(path: "Index"), photos: nil)
            files.useEncoder(
                FileEncoder(
                    revision: "test",
                    documents: { texts in
                        // timing-ok: the fake encoder's pacing; nothing is judged by how long it takes.
                        try await Task.sleep(for: .milliseconds(5))
                        embedded.withLock { for text in texts { $0[text, default: 0] += 1 } }
                        return Self.vectors(texts)
                    }, query: { _ in [1] }))
            files.add(docs)
            // Every one of these reports the whole approved folder, the slowest kind of change.
            var saves = 0
            func oldLeft() -> Int { 400 - embedded.withLock { $0.keys.filter { $0.contains("document old") }.count } }
            while oldLeft() > 0, saves < 2000 {
                saves += 1
                try store.write("Docs/Busy.md", "save \(saves)")
                files.changed([docs])
                // timing-ok: pacing only. The loop is capped by saves, 40 for each batch the backlog needs.
                try await Task.sleep(for: .milliseconds(5))
            }
            #expect(oldLeft() == 0, "after \(saves) saves")
            await files.wait()
            let counts = embedded.withLock { $0 }
            #expect(counts.filter { $0.key.contains("document old") }.allSatisfy { $0.value == 1 })
            #expect(counts.keys.contains("Busy.md document save \(saves)"))
            #expect(counts.keys.filter { $0.hasPrefix("Busy.md") }.count < 10)
        }

        @Test("Changes are let in once per interval, however often files are saved")
        func changesAreLimited() async throws {
            for n in 0..<80 { try store.write("Docs/Old/\(n).md", "old \(n)") }
            let docs = docs
            let looks = Mutex(0)
            let encoder = FileEncoder(revision: "test", documents: { Self.vectors($0) }, query: { _ in [1] })
            let index = FileIndex(
                directory: store.url.appending(path: "Index"), photos: nil, changesApart: .seconds(600))
            try await index.scan(
                scope(), encoder: encoder, photosOnly: false,
                changes: {
                    looks.withLock { $0 += 1 }
                    return [docs]
                }
            ) { _ in }
            #expect(looks.withLock { $0 } == 1)
        }

        @Test("A file saved many times waits once, and unchanged neighbors aren't queued again")
        func waitsOnce() throws {
            let file = { (name: String, date: Double) in
                FileItem(url: URL(filePath: "/\(name).md"), kind: "document", modified: date, size: 1, used: 0)
            }
            let backlog = FileBacklog(
                FileFindings(texts: [file("a", 1), file("b", 1), file("c", 1)]), scope: FileScope(),
                db: try FileDatabase(directory: store.url),
                encoder: FileEncoder(revision: "test", documents: { _ in [] }, query: { _ in [] }))
            #expect(backlog.startRound().texts.count == 3)
            for save in 2...5 {
                backlog.add(FileFindings(texts: [file("a", Double(save)), file("b", 1)], touched: ["/a.md", "/c.md"]))
            }
            #expect(backlog.outdated == ["/a.md", "/c.md"])
            #expect(backlog.startRound().texts == [file("a", 5)])
            #expect(backlog.outdated.isEmpty)
        }

        /// MORSE_FILE_SEEDS=50 runs more.
        private static let seeds = 0..<(ProcessInfo.processInfo.environment["MORSE_FILE_SEEDS"].flatMap(Int.init) ?? 3)

        @Test("Random edits during a backlog end in exactly what a fresh full scan stores", arguments: seeds)
        func randomEdits(seed: Int) async throws {
            try FileEditor.start(in: store)
            let docs = docs
            let editor = Mutex((FileEditor(seed: UInt64(seed)), round: 0, events: Set<URL>(), failure: String?.none))
            let encoder = FileEncoder(
                revision: "test",
                documents: { texts in
                    // Between reading the files and saving their vectors, the worst moment for an edit.
                    editor.withLock {
                        guard $0.round < 40 else { return }
                        do { $0.events.formUnion(try $0.0.edit(docs, round: $0.round)) } catch {
                            $0.failure = "\(error)"
                        }
                        $0.round += 1
                    }
                    return Self.vectors(texts)
                }, query: { _ in [1] })
            let live = store.url.appending(path: "Live")
            let index = FileIndex(directory: live, photos: nil, changesApart: .zero)
            let take: @Sendable () -> Set<URL> = {
                editor.withLock {
                    defer { $0.events = [] }
                    return $0.events
                }
            }
            try await index.scan(scope(), encoder: encoder, photosOnly: false, changes: { take() }) { _ in }
            while case let events = take(), !events.isEmpty {
                try await index.scan(scope(), encoder: encoder, events: events, photosOnly: false, changes: { take() })
                {
                    _ in
                }
            }
            #expect(editor.withLock { $0.failure } == nil)
            #expect(editor.withLock { $0.round } > 0)
            let calm = FileEncoder(revision: "test", documents: { Self.vectors($0) }, query: { _ in [1] })
            let fresh = store.url.appending(path: "Fresh")
            try await FileIndex(directory: fresh, photos: nil).scan(scope(), encoder: calm, photosOnly: false) { _ in
            }
            #expect(try storedFiles(live) == storedFiles(fresh), "seed \(seed)")
        }

        @Test("A recording replaced while it is indexed keeps no moments from the old one", arguments: [true, false])
        func replacedRecording(kept: Bool) async throws {
            let file = docs.appending(path: "talk.wav")
            try FileManager.default.createDirectory(at: docs, withIntermediateDirectories: true)
            try MediaFixture.recording(file)
            let encoder = FileEncoder(
                revision: "test", documents: { Self.vectors($0) }, query: { _ in [1] }, audio: { [$0.max() ?? 0] })
            let live = store.url.appending(path: "Live")
            let docs = docs
            let looks = Mutex(0)
            try await FileIndex(directory: live, photos: nil, changesApart: .zero).scan(
                scope(), encoder: encoder, photosOnly: false,
                changes: {
                    // After the walk, before the recording, at its silent start, then before its sound.
                    let look = looks.withLock {
                        $0 += 1
                        return $0
                    }
                    guard look == 4 else { return [] }
                    try? FileManager.default.removeItem(at: file)
                    if kept { try? MediaFixture.recording(file, volume: 0.5) }
                    return [docs]
                }
            ) { _ in }
            #expect(looks.withLock { $0 } >= 4)
            let fresh = store.url.appending(path: "Fresh")
            try await FileIndex(directory: fresh, photos: nil).scan(scope(), encoder: encoder, photosOnly: false) { _ in
            }
            #expect(try storedFiles(live) == storedFiles(fresh))
            let item = FileItem(url: file, kind: "audio", modified: 0, size: 0, used: 0)
            #expect(try FileDatabase(directory: live).lastSecond(.sound, for: item) == (kept ? 25 : nil))
        }
    }
#endif
