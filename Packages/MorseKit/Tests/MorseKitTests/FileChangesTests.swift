#if os(macOS)
    import Foundation
    import SQLite3
    import Synchronization
    import Testing

    @testable import MorseSearch

    @Suite struct FileChangesTests {
        private let store = TestFolder()
        private var docs: URL {
            store.url.appending(path: "Docs", directoryHint: .isDirectory).resolvingSymlinksInPath()
        }

        private static let encoder = FileEncoder(
            revision: "test", documents: { texts in texts.map { [Float($0.utf8.reduce(0) { $0 + Int($1) })] } },
            query: { _ in [1] })

        private func scope() throws -> FileScope {
            var scope = FileScope(folders: [docs], enabled: true)
            let bound = scope.bindVolumes()
            try #require(bound)
            return scope
        }

        /// Everything stored about every file: kind, dates, size, words and vector.
        private func contents(_ index: URL) throws -> [String] {
            var db: OpaquePointer?
            defer { sqlite3_close(db) }
            try #require(sqlite3_open(index.appending(path: "Files.sqlite").path, &db) == SQLITE_OK)
            var statement: OpaquePointer?
            defer { sqlite3_finalize(statement) }
            let sql = """
                SELECT concat_ws('|', path, kind, modified, size, used, name, terms, hex(vector))
                FROM files JOIN words ON files.rowid=words.rowid ORDER BY path
                """
            try #require(sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK)
            var rows: [String] = []
            while sqlite3_step(statement) == SQLITE_ROW {
                rows.append(String(cString: sqlite3_column_text(statement, 0)))
            }
            return rows
        }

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

        /// Each seed makes 25 rounds of edits. MORSE_FILE_SEEDS=50 runs more.
        private static let seeds = 0..<(ProcessInfo.processInfo.environment["MORSE_FILE_SEEDS"].flatMap(Int.init) ?? 3)

        @Test("Scanning only changed folders stores exactly what a fresh full scan stores", arguments: seeds)
        func matchesFullScan(seed: Int) async throws {
            var random = Random(state: UInt64(seed))
            let files = FileManager.default
            // "Q-old" and "Q0" sort on either side of "Q/", so a loose path range would mix them up.
            for path in [
                "", "P", "P/a", "P/a/b", "P/Q", "P/Q/x", "P/Q/x/y", "P/Q-old", "P/Q0", "P/Ünï", "plain", "plain/z",
            ] {
                for name in 0..<3 { try store.write("Docs/\(path)/\(name).md", "\(path) \(name)") }
            }
            try store.write("Docs/P/Package.swift")
            try store.write("Docs/P/Q/go.mod")
            try store.write("Docs/P/Q-old/go.mod")
            let scope = try scope()
            let live = store.url.appending(path: "Live")
            let index = FileIndex(directory: live, photos: nil)
            try await index.scan(scope, encoder: Self.encoder, photosOnly: false) { _ in }
            for round in 0..<25 {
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
                try await index.scan(scope, encoder: Self.encoder, events: events, photosOnly: false) { _ in }
                let fresh = store.url.appending(path: "Fresh\(round)")
                try await FileIndex(directory: fresh, photos: nil)
                    .scan(self.scope(), encoder: Self.encoder, photosOnly: false) { _ in }
                try #require(
                    try contents(live) == contents(fresh), "seed \(seed), round \(round): \(events.map(\.path))")
                try files.removeItem(at: fresh)
            }
        }

        @Test("One save in a project reads and embeds its folder only, and moves the project's date")
        func oneSave() async throws {
            for n in 0..<200 { try store.write("Docs/App/Other/\(n).txt", "same") }
            let file = try store.write("Docs/App/Sources/Main.md", "before")
            try store.write("Docs/App/Package.swift")
            let scope = try scope()
            let embedded = Mutex<[String]>([])
            let encoder = FileEncoder(
                revision: "test",
                documents: { texts in
                    embedded.withLock { $0 += texts }
                    return texts.map { _ in [1] }
                }, query: { _ in [1] })
            let directory = store.url.appending(path: "Index")
            let index = FileIndex(directory: directory, photos: nil)
            try await index.scan(scope, encoder: encoder, photosOnly: false) { _ in }
            embedded.withLock { $0 = [] }
            try "after".write(to: file, atomically: true, encoding: .utf8)
            let later = Date(timeIntervalSince1970: 4_000_000_000)
            try FileManager.default.setAttributes([.modificationDate: later], ofItemAtPath: file.path)
            let progress = Mutex<[LocalFiles.Status]>([])
            let sources = docs.appending(path: "App/Sources", directoryHint: .isDirectory)
            try await index.scan(scope, encoder: encoder, events: [sources], photosOnly: false) { status in
                progress.withLock { $0.append(status) }
            }
            // A scan reports every 64 files, so reading the 200 beside it would show up here.
            #expect(progress.withLock { $0 } == [.embedding(0, 2), .ready(206)])
            #expect(embedded.withLock { $0 } == ["Sources folder ", "Main.md document after"])
            var used: Double?
            try FileDatabase(directory: directory).read { item, _ in
                if item.kind == "project" { used = item.used }
            }
            #expect(used == later.timeIntervalSince1970)
        }

        @Test("When macOS drops file events, every approved folder is scanned again, projects included")
        @MainActor func droppedEvents() async throws {
            try store.write("Docs/App/Package.swift")
            try store.write("Docs/App/Sources/Deep/Main.md", "before")
            let files = LocalFiles(directory: store.url.appending(path: "Index"), photos: nil)
            files.add(docs)
            await files.wait()
            try store.write("Docs/App/Sources/Deep/Main.md", "marigold")
            files.changed(nil)
            await files.wait()
            #expect(try await files.search("marigold").map(\.url.lastPathComponent) == ["Main.md"])
        }

        @Test("A change macOS never reported is found by a later scan of the whole project, at most once an hour")
        @MainActor func missedEvent() async throws {
            try store.write("Docs/App/Package.swift")
            try store.write("Docs/App/Nested/go.mod")
            try store.write("Docs/App/Nested/Sources/Main.md", "one")
            try store.write("Docs/App/Notes/Plan.md", "before")
            try store.write("Docs/Loose/List.md", "one")
            let files = LocalFiles(directory: store.url.appending(path: "Index"), photos: nil)
            files.recheckDelay = (quiet: .seconds(7200), apart: .seconds(3600))
            files.add(docs)
            await files.wait()
            #expect(files.recheck == nil)
            func save(_ folder: String, _ text: String) async throws {
                try store.write("Docs/\(folder)/New.md", text)
                files.changed([docs.appending(path: folder, directoryHint: .isDirectory)])
                await files.wait()
            }
            try await save("Loose", "two")
            #expect(files.recheck == nil)

            // Nobody reports this one. It's in the outer project, and the saves are in the nested one.
            try store.write("Docs/App/Notes/Plan.md", "marigold")
            try await save("App/Nested/Sources", "two")
            let due = try #require(files.recheck?.due)
            try await save("App/Nested/Sources", "three")
            #expect(files.recheck?.due == due, "steady saves must not postpone the check")
            #expect(try await files.search("marigold").isEmpty)

            files.recheckDelay.quiet = .zero
            try await save("App/Nested/Sources", "four")
            await files.recheck?.task.value
            await files.wait()
            #expect(try await files.search("marigold").map(\.url.lastPathComponent) == ["Plan.md"])
            #expect(files.recheck == nil)

            try await save("App/Nested/Sources", "five")
            #expect(try #require(files.recheck?.due) > .now + .seconds(3500))
            files.togglePause()
            await files.wait()
            #expect(files.recheck == nil)
        }
    }
#endif
