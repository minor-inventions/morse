import Foundation
import Synchronization
import Testing

@testable import MorseSearch

#if os(macOS)
    import AVFoundation
#endif

private final class LibraryFixture: PhotoLibrary {
    struct State {
        var authorized = false
        var requests = 0
        var scans = 0
        var items: [FileItem] = []
        var change: (@Sendable () -> Void)?
        var preview: FileImage?
        #if os(macOS)
            var media: LocalMedia?
        #endif
    }

    let state = Mutex(State())
    var authorized: Bool { state.withLock { $0.authorized } }
    func requestAccess() async { state.withLock { $0.requests += 1 } }
    func items() throws -> [FileItem] {
        state.withLock {
            $0.scans += 1
            return $0.items
        }
    }
    func current(_ item: FileItem) -> Bool {
        var source = item
        source.moment = nil
        return state.withLock { $0.authorized && $0.items.contains(source) }
    }
    func image(_ item: FileItem, maxSide: Int) async -> FileImage? {
        guard current(item) else { return nil }
        return state.withLock { $0.preview }
    }
    #if os(macOS)
        func video(_ item: FileItem) async -> LocalMedia? {
            guard current(item) else { return nil }
            return state.withLock { $0.media }
        }
    #endif
    func link(_ item: FileItem) async -> URL? {
        guard current(item) else { return nil }
        return item.photoLink(album: "11111111-2222-3333-4444-555555555555/L0/040")
    }
    func observe(_ changed: @escaping @Sendable () -> Void) -> AnyObject? {
        state.withLock { $0.change = changed }
        return NSObject()
    }
}

@MainActor @Suite(.timeLimit(.minutes(2))) struct PhotoLibraryTests {
    private let store = TestFolder()
    private let source = LibraryFixture()
    private var directory: URL { store.url.appending(path: "Search") }
    private var home: URL { store.url.appending(path: "Home").standardizedFileURL }

    private func photo(_ name: String = "Lake & sun #1.jpg", modified: Double = 1, screenshot: Bool = false) throws
        -> FileItem
    {
        try #require(
            FileItem.photo(
                id: "BBBAAAAA-1111-2222-3333-ABCDEF123456/L0/001", name: name, screenshot: screenshot,
                modified: modified, taken: 2))
    }

    @Test("Only explicit setup requests permission. Denial keeps folders searchable and enabling access works later")
    func access() async throws {
        _ = try store.write("Home/Documents/Lake.md")
        let draft = FileSetup(home: home, photos: true)
        let files = LocalFiles(directory: directory, photos: source)
        let image = try photo()
        source.state.withLock { $0.items = [image] }
        files.startWatching()
        #expect(draft.photos)
        #expect(source.state.withLock { $0.requests } == 0)
        #expect(files.start(draft))
        await files.wait()
        #expect(files.needsPhotoAccess)
        #expect(source.state.withLock { $0.requests } == 1)
        #expect(source.state.withLock { $0.scans } == 0)
        #expect(try await files.search("Lake").count == 1)
        source.state.withLock { $0.authorized = true }
        files.recheckPhotoAccess()
        await files.wait()
        #expect(!files.needsPhotoAccess)
        #expect(try await files.search("Lake").count == 2)
        let item = try #require(try await files.search("Lake photos").first)
        #expect(item == image)
        #expect(!files.canReveal(item))
        #expect(
            await files.photoLink(item)?.absoluteString
                == "photos:albums?albumUuid=11111111-2222-3333-4444-555555555555&assetUuid=BBBAAAAA-1111-2222-3333-ABCDEF123456"
        )
        #expect(try await files.search("Lake photos today").isEmpty)
        files.changed([home.appending(path: "Documents")])
        await files.wait()
        #expect(try await files.search("Lake").count == 2)
        #expect(source.state.withLock { $0.scans } == 1)
        files.togglePause()
        await files.wait()
        source.state.withLock { $0.authorized = false }
        files.recheckPhotoAccess()
        await files.wait()
        #expect(try await files.search("Lake").count == 1)
        #expect(await files.photoLink(item) == nil)
        #expect(await files.thumbnail(item) == nil)
        try FileDatabase(directory: directory).read { row, _ in #expect(!row.isPhoto) }
        files.includePhotos(false)
        await files.wait()
        let reopened = LocalFiles(directory: directory, photos: source)
        #expect(!reopened.includesPhotos)
        #expect(reopened.paused)
        await reopened.wait()
        #expect(source.state.withLock { $0.requests } == 1)
    }

    @Test("A Photos-only selection persists. Edits, hidden assets and deletions invalidate old results")
    func updates() async throws {
        let first = try photo()
        source.state.withLock {
            $0.authorized = true; $0.items = [first]
        }
        let files = LocalFiles(directory: directory, photos: source)
        #expect(files.start(FileSetup(home: home, photos: true)))
        await files.wait()
        let reopened = LocalFiles(directory: directory, photos: source)
        reopened.startWatching()
        #expect(reopened.configured && reopened.includesPhotos && reopened.folders.isEmpty)
        #expect(try await reopened.search("lake").first == first)
        let edited = try photo("Clouds.jpg", modified: 3)
        source.state.withLock { $0.items = [edited] }
        #expect(try await reopened.search("lake").isEmpty)
        let notify = try #require(source.state.withLock { $0.change })
        notify()
        while reopened.photoRevision == 0 { try Task.checkCancellation(); await Task.yield() }
        await reopened.wait()
        #expect(try await reopened.search("clouds").first == edited)
        #expect(await reopened.photoLink(first) == nil)
        source.state.withLock { $0.items = [] }
        #expect(try await reopened.search("photos").isEmpty)
        reopened.photosChanged()
        await reopened.wait()
        #expect(reopened.status == .ready(0))
        reopened.includePhotos(false)
        await reopened.wait()
        #expect(!reopened.configured)
        #expect(!FileManager.default.fileExists(atPath: directory.appending(path: "Files.sqlite").path))
    }

    @Test("Existing folders stay opted out and disabling Photos prunes its rows even with permission")
    func optOut() async throws {
        _ = try store.write("Home/Documents/Letter.txt")
        let folder = home.appending(path: "Documents", directoryHint: .isDirectory)
        let files = LocalFiles(directory: directory, photos: source)
        files.add(folder)
        await files.wait()
        let reopened = LocalFiles(directory: directory, photos: source)
        let image = try photo()
        source.state.withLock {
            $0.authorized = true; $0.items = [image]
        }
        reopened.refresh()
        await reopened.wait()
        #expect(source.state.withLock { $0.scans } == 0)
        reopened.includePhotos(true)
        await reopened.wait()
        #expect(try await reopened.search("photos").first == image)
        reopened.includePhotos(false)
        await reopened.wait()
        try FileDatabase(directory: directory).read { row, _ in #expect(!row.isPhoto) }
        #expect(await reopened.photoLink(image) == nil)
        #expect(try await reopened.search("letter").count == 1)
    }

    #if os(macOS)
        @Test("PhotoKit requests exclude hidden items and never fetch from iCloud")
        func policy() {
            let library = SystemPhotos()
            #expect(!library.options.includeHiddenAssets)
            #expect(!library.imageOptions.isNetworkAccessAllowed)
            #expect(!library.videoOptions.isNetworkAccessAllowed)
        }

        @Test("A local Photos movie supports seeking and disappears when access is removed")
        func video() async throws {
            let item = try #require(
                FileItem.photo(
                    id: "movie/L0/1", name: "5.mov", screenshot: false,
                    video: true, modified: 1, taken: 1))
            let url = store.url.appending(path: "5.mov")
            try await MediaFixture.movie(url)
            source.state.withLock {
                $0.authorized = true
                $0.items = [item]
                $0.media = LocalMedia(asset: AVURLAsset(url: url))
            }
            let files = LocalFiles(directory: directory, photos: source)
            let count = MediaFixture.Counter()
            files.useEncoder(MediaFixture.encoder(count))
            files.includePhotos(true)
            await files.wait()
            let match = try #require(try await files.search("video of a square").first)
            #expect(match.isPhoto && match.moment?.seconds == 6)
            let player = try #require(await files.player(for: match))
            #expect(abs(player.currentTime().seconds - 6) < 0.1)
            source.state.withLock { $0.authorized = false }
            files.recheckPhotoAccess()
            await files.wait()
            #expect(await files.player(for: match) == nil)
            #expect(try await files.search("video of a square").isEmpty)
        }

        @Test("Synthetic Photos screenshots reach Vision and the visual encoder locally. Edits replace both")
        func pixels() async throws {
            let image = try photo("001.png", screenshot: true)
            let calls = Mutex(0)
            let files = LocalFiles(directory: directory, photos: source)
            files.useEncoder(
                FileEncoder(
                    revision: "test", documents: { _ in [] }, query: { _ in [1] },
                    image: { _ in
                        calls.withLock { $0 += 1 }; return [0.85]
                    }))
            source.state.withLock {
                $0.authorized = true
                $0.items = [image]
            }
            files.includePhotos(true)
            await files.wait()
            #expect(try await files.search("screenshots").isEmpty)
            for (i, fixture) in [ImageFixture.message, .circle].enumerated() {
                try fixture.write("Preview.png", in: store)
                let url = store.url.appending(path: "Preview.png").standardizedFileURL
                let item = FileTree.item(url, try #require(FileTree.attributes(url)))
                let preview = try #require(
                    await FileImage.read(item, in: FileScope(folders: [url.deletingLastPathComponent()]), maxSide: 1024)
                )
                let first = i == 0
                let current = first ? image : try photo("001.png", modified: 5, screenshot: true)
                source.state.withLock {
                    $0.authorized = true; $0.items = [current]; $0.preview = preview
                }
                files.photosChanged()
                await files.wait()
                #expect(try await files.search("payment declined", byMeaning: false).count == (first ? 1 : 0))
                #expect(try await files.search("photo of a shape").first == current)
                #expect(await files.thumbnail(current) != nil)
                files.refresh()
                await files.wait()
            }
            #expect(calls.withLock { $0 } == 2)
        }
    #endif
}
