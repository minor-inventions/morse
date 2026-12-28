#if os(macOS)
    import Foundation
    import Synchronization
    import Testing

    @testable import MorseSearch

    /// Screenshots are saved by name first and read afterwards. These stop in between.
    @Suite struct ScreenshotTextTests {
        private let store = TestFolder()
        private var docs: URL {
            store.url.appending(path: "Docs", directoryHint: .isDirectory).resolvingSymlinksInPath()
        }
        private var directory: URL { store.url.appending(path: "Index") }

        private func scope(excluding: [URL] = []) throws -> FileScope {
            var scope = FileScope(folders: [docs], exclusions: excluding, enabled: true)
            let bound = scope.bindVolumes()
            try #require(bound)
            return scope
        }

        private func write(_ count: Int) throws {
            for n in 1...count { try ImageFixture.message.write("Docs/Screenshot \(n).png", in: store) }
            // "zebra" sorts and is walked after the screenshots.
            try store.write("Docs/zebra.md", "stripes")
        }

        private func unread(_ index: URL) throws -> Int { try FileDatabase(directory: index).unread().count }

        private func rows(_ index: URL) throws -> [FileItem] {
            var rows: [FileItem] = []
            try FileDatabase(directory: index).read { item, _ in rows.append(item) }
            return rows.sorted { $0.id < $1.id }
        }

        private func found(_ text: String, _ index: FileIndex, _ scope: FileScope) async throws -> [String] {
            try await index.search(text, scope: scope, encoder: nil).map(\.url.lastPathComponent).sorted()
        }

        /// Scan until `read` screenshots have been read, then stop as a pause or quit would.
        private func interrupt(_ index: FileIndex, _ scope: FileScope, after read: Int) async throws {
            let reports = Mutex(0)
            let task = Task {
                try await index.scan(scope, encoder: nil, photosOnly: false) { _ in
                    let count = reports.withLock { count in
                        count += 1
                        return count
                    }
                    if count > read { withUnsafeCurrentTask { $0?.cancel() } }
                }
            }
            await #expect(throws: CancellationError.self) { try await task.value }
        }

        @Test("Names are searchable before any screenshot is read, and it isn't ready until the last one is")
        func namesFirst() async throws {
            try write(3)
            let (index, scope, directory) = (FileIndex(directory: directory, photos: nil), try scope(), directory)
            let left = Mutex<[Int]>([])
            try await index.scan(scope, encoder: nil, photosOnly: false) { status in
                let names = (try? FileDatabase(directory: directory).count()) ?? 0
                let unread = (try? FileDatabase(directory: directory).unread().count) ?? -1
                #expect(names == 5)
                #expect(status == (unread == 0 ? .ready(5) : .scanning(5)))
                left.withLock { $0.append(unread) }
            }
            #expect(left.withLock { $0 } == [3, 2, 1, 0])
            #expect(try await found("payment declined", index, scope).count == 3)
        }

        @Test("Quitting midway keeps names and finished text, and the next launch reads only the rest")
        func quit() async throws {
            try write(4)
            let scope = try scope()
            try await interrupt(FileIndex(directory: directory, photos: nil), scope, after: 2)
            #expect(try unread(directory) == 2)
            let next = FileIndex(directory: directory, photos: nil)
            #expect(try await found("payment declined", next, scope).count == 2)
            let owed = try await next.search("screenshot", scope: scope, encoder: nil)
            #expect(owed.count == 4)
            #expect(owed.allSatisfy { $0.size > 0 }, "a waiting screenshot still has its real size, for its preview")
            let reports = Mutex<[LocalFiles.Status]>([])
            try await next.scan(scope, encoder: nil, photosOnly: false) { s in reports.withLock { $0.append(s) } }
            #expect(reports.withLock { $0 } == [.scanning(6), .scanning(6), .ready(6)])
            let fresh = store.url.appending(path: "Fresh")
            try await FileIndex(directory: fresh, photos: nil).scan(scope, encoder: nil, photosOnly: false) { _ in }
            #expect(try rows(directory) == rows(fresh))
            #expect(try await found("payment declined", next, scope).count == 4)
        }

        @Test("A scan of another folder also finishes screenshots left waiting")
        func leftWaiting() async throws {
            try write(2)
            let (index, scope) = (FileIndex(directory: directory, photos: nil), try scope())
            try store.write("Docs/Other/a.md", "a")
            // A new index, as after a restart.
            try await interrupt(FileIndex(directory: directory, photos: nil), scope, after: 1)
            let other = docs.appending(path: "Other", directoryHint: .isDirectory)
            try await index.scan(scope, encoder: nil, events: [other], photosOnly: false) { _ in }
            #expect(try unread(directory) == 0)
            #expect(try await found("payment declined", index, scope).count == 2)
        }

        @Test("Pause, exclusions, removal and Clear hold for screenshots left waiting")
        func scopes() async throws {
            try write(2)
            try ImageFixture.message.write("Docs/Private/Screenshot 9.png", in: store)
            let index = FileIndex(directory: directory, photos: nil)
            try await interrupt(index, scope(), after: 0)
            #expect(try unread(directory) == 3)
            var paused = try scope()
            paused.paused = true
            try await index.scan(paused, encoder: nil, photosOnly: false) { #expect($0 == .paused(6)) }
            #expect(try unread(directory) == 3)
            let excluded = try scope(excluding: [docs.appending(path: "Private", directoryHint: .isDirectory)])
            try FileManager.default.removeItem(at: docs.appending(path: "Screenshot 1.png"))
            try await index.scan(excluded, encoder: nil, photosOnly: false) { _ in }
            #expect(try await found("payment declined", index, excluded) == ["Screenshot 2.png"])
            #expect(try await found("screenshot", index, excluded) == ["Screenshot 2.png"])
            try ImageFixture.message.write("Docs/Screenshot 3.png", in: store)
            try await interrupt(index, excluded, after: 0)
            try await index.scan(FileScope(), encoder: nil, photosOnly: false) { #expect($0 == .empty) }
            #expect(!FileManager.default.fileExists(atPath: directory.appending(path: "Files.sqlite").path))
        }

        @Test("Screenshots on a drive that isn't connected keep waiting, and the index says it's incomplete")
        func driveGone() async throws {
            try write(1)
            let index = FileIndex(directory: directory, photos: nil)
            try await interrupt(index, scope(), after: 0)
            var gone = try scope()
            gone.volumes = [docs.path: "another drive"]
            let last = Mutex<LocalFiles.Status?>(nil)
            try await index.scan(gone, encoder: nil, photosOnly: false) { s in last.withLock { $0 = s } }
            guard case .incomplete = last.withLock({ $0 }) else { Issue.record("said it was done"); return }
            #expect(try unread(directory) == 1)
            try await index.scan(scope(), encoder: nil, photosOnly: false) { _ in }
            #expect(try unread(directory) == 0)
        }

        @Test("An empty or broken screenshot is read once, not on every scan")
        func broken() async throws {
            try store.write("Docs/Screenshot empty.png", "")
            try store.write("Docs/Screenshot broken.png", "not a picture")
            let (index, scope) = (FileIndex(directory: directory, photos: nil), try scope())
            try await index.scan(scope, encoder: nil, photosOnly: false) { _ in }
            #expect(try unread(directory) == 0)
            try await index.scan(scope, encoder: nil, photosOnly: false) { #expect($0 == .ready(3)) }
        }
    }
#endif
