#if os(macOS)
    import Foundation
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

        /// Each seed makes 25 rounds of edits. MORSE_FILE_SEEDS=50 runs more.
        private static let seeds = 0..<(ProcessInfo.processInfo.environment["MORSE_FILE_SEEDS"].flatMap(Int.init) ?? 3)

        @Test("Scanning only changed folders stores exactly what a fresh full scan stores", arguments: seeds)
        func matchesFullScan(seed: Int) async throws {
            var editor = FileEditor(seed: UInt64(seed))
            let files = FileManager.default
            try FileEditor.start(in: store)
            let scope = try scope()
            let live = store.url.appending(path: "Live")
            let index = FileIndex(directory: live, photos: nil)
            try await index.scan(scope, encoder: Self.encoder, photosOnly: false) { _ in }
            for round in 0..<25 {
                let events = try editor.edit(docs, round: round)
                try await index.scan(scope, encoder: Self.encoder, events: events, photosOnly: false) { _ in }
                let fresh = store.url.appending(path: "Fresh\(round)")
                try await FileIndex(directory: fresh, photos: nil)
                    .scan(self.scope(), encoder: Self.encoder, photosOnly: false) { _ in }
                try #require(
                    try storedFiles(live) == storedFiles(fresh), "seed \(seed), round \(round): \(events.map(\.path))")
                try files.removeItem(at: fresh)
            }
        }

        @Test("One save in a project reads its folder only, embeds that file only, and moves the project's date")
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
            #expect(progress.withLock { $0 } == [.embedding(0, 1), .ready(206)])
            #expect(embedded.withLock { $0 } == ["Main.md document after"])
            var used: Double?
            try FileDatabase(directory: directory).read { item, _ in
                if item.kind == "project" { used = item.used }
            }
            #expect(used == later.timeIntervalSince1970)
            let fresh = store.url.appending(path: "Fresh")
            try await FileIndex(directory: fresh, photos: nil)
                .scan(self.scope(), encoder: encoder, photosOnly: false) { _ in }
            #expect(
                try storedFiles(directory) == storedFiles(fresh), "the folder keeps its vector and gets its new date")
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
