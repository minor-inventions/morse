import Foundation
import Synchronization
import Testing

@testable import MorseSearch

#if os(macOS)
    import CoreGraphics
    import CoreText
#endif

@MainActor @Suite struct LocalFilesTests {
    private let store = TestFolder()
    private var docs: URL { store.url.appending(path: "Docs").resolvingSymlinksInPath() }
    private var directory: URL { store.url.appending(path: "Index") }

    @Test("No files before opt-in. A chosen folder survives a restart, and clear removes its data only")
    func persistent() async throws {
        let file = try store.write("Docs/Fall/Plans.md", "Rebuild the amphitheatre by October")
        _ = try store.write("Other/Outside.md", "amphitheatre")
        let files = LocalFiles(directory: directory)
        #expect(try await files.search("amphitheatre").isEmpty)
        files.add(docs)
        await files.wait()
        #expect(files.status == .ready(3))
        #expect(try await files.search("amphitheatre").map(\.url.lastPathComponent) == ["Plans.md"])
        #expect(try await files.search("Fall folder").map(\.url.lastPathComponent) == ["Fall"])
        let reloaded = LocalFiles(directory: directory)
        #expect(try await reloaded.search("my plans file").count == 1)
        reloaded.clear()
        await reloaded.wait()
        #expect(LocalFiles(directory: directory).folders.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: directory.appending(path: "Files.sqlite").path))
        #expect(FileManager.default.fileExists(atPath: file.path))
    }

    @Test("A different volume at a saved path cannot inherit the selection or erase the offline index")
    func replacedDrive() async throws {
        _ = try store.write("Docs/Initial.md", "thrush")
        let files = LocalFiles(directory: directory)
        files.add(docs)
        await files.wait()
        let settings = directory.appending(path: "Folders.plist")
        let original = try Data(contentsOf: settings)
        var selection = try PropertyListDecoder().decode(FileScope.self, from: original)
        selection.volumes = [docs.path: "absent-drive"]
        try PropertyListEncoder().encode(selection).write(to: settings)
        _ = try store.write("Docs/Other.md", "kingfisher")
        let offline = LocalFiles(directory: directory)
        offline.refresh()
        await offline.wait()
        #expect(try await offline.search("thrush").isEmpty)
        #expect(try await offline.search("kingfisher").isEmpty)
        try original.write(to: settings)
        let reconnected = LocalFiles(directory: directory)
        #expect(try await reconnected.search("thrush").count == 1)
        #expect(try await reconnected.search("kingfisher").isEmpty)
    }

    @Test("An interrupted clear finishes on the next launch")
    func interruptedClear() async throws {
        let file = try store.write("Docs/Notes.txt", "private notes")
        let files = LocalFiles(directory: directory)
        files.add(docs)
        await files.wait()
        let db = directory.appending(path: "Files.sqlite")
        try #require(FileManager.default.fileExists(atPath: db.path))
        try PropertyListEncoder().encode(FileScope()).write(to: directory.appending(path: "Folders.plist"))
        let restored = LocalFiles(directory: directory)
        await restored.wait()
        #expect(!restored.configured)
        #expect(!FileManager.default.fileExists(atPath: db.path))
        #expect(FileManager.default.fileExists(atPath: file.path))
    }

    @Test("Meeting notes match documents without restricting the results to recordings")
    func meetingNotes() async throws {
        _ = try store.write("Docs/Meeting Notes.md", "agenda")
        _ = try store.write("Docs/Other Notes.md", "personal")
        let files = LocalFiles(directory: directory)
        files.add(docs)
        await files.wait()
        let request = try #require(FileRequest.parse("search my files for meeting notes"))
        #expect(try await files.search(request.text).map(\.url.lastPathComponent) == ["Meeting Notes.md"])
        #expect(FileQuery("meeting notes PDF").kind == "pdf")
        #expect(FileQuery("my podcast project").kind == "project")
        #expect(FileQuery("my podcast project").terms == ["podcast"])
        for phrase in ["the meeting where we discussed the Atlas project", "the recording about the Atlas project"] {
            #expect(FileQuery(phrase).kind == "media")
            #expect(FileQuery(phrase).terms == ["atlas", "project"])
        }
    }

    @Test("Projects, modified dates, removal and a paused index")
    func updates() async throws {
        let file = try store.write("Docs/Garden/Notes.txt", "blooms")
        _ = try store.write("Docs/Garden/Package.swift", "ignoreSourceContent")
        try FileManager.default.setAttributes(
            [.modificationDate: Date(timeIntervalSince1970: 100)], ofItemAtPath: file.path)
        let files = LocalFiles(directory: directory)
        files.add(docs)
        await files.wait()
        #expect(try await files.search("Garden project").map(\.kind) == ["project"])
        #expect(try await files.search("ignoreSourceContent").isEmpty)
        #expect(try await files.search("blooms today").isEmpty)
        files.togglePause()
        await files.wait()
        _ = try store.write("Docs/Garden/Notes.txt", "lavender and marigolds")
        #expect(try await files.search("lavender").isEmpty)
        files.togglePause()
        await files.wait()
        let found = try await files.search("lavender today")
        let result = try #require(found.first)
        #expect(try await files.search("blooms").isEmpty)
        try FileManager.default.removeItem(at: file)
        #expect(!files.canReveal(result))
        #expect(try await files.search("lavender").isEmpty)
        files.refresh()
        await files.wait()
        #expect(files.status == .ready(3))
    }

    @Test("Exclusions apply immediately and survive pause, symlinks and sensitive paths are never indexed")
    func scope() async throws {
        for path in [
            "Docs/.hidden/a.txt", "Docs/node_modules/b.txt", "Docs/passwords.txt", "Docs/sample.pem",
            "Elsewhere/private.txt", "Docs/Keep/Real.txt",
        ] {
            _ = try store.write(path, "privateword")
        }
        try FileManager.default.createSymbolicLink(
            at: docs.appending(path: "link.txt"),
            withDestinationURL: store.url.appending(path: "Elsewhere/private.txt"))
        let files = LocalFiles(directory: directory)
        files.add(docs)
        await files.wait()
        let matches = try await files.search("privateword")
        #expect(matches.map(\.url.lastPathComponent) == ["Real.txt"])
        let item = try #require(matches.first)
        files.togglePause()
        files.add(docs.appending(path: "Keep"), excluding: true)
        #expect(!files.canReveal(item))
        await files.wait()
        #expect(try await files.search("privateword").isEmpty)
        files.remove(try #require(files.exclusions.first))
        files.togglePause()
        await files.wait()
        #expect(try await files.search("privateword").count == 1)
        try FileManager.default.removeItem(at: item.url)
        try FileManager.default.createSymbolicLink(
            at: item.url, withDestinationURL: store.url.appending(path: "Elsewhere/private.txt"))
        #expect(!files.canReveal(item))
    }

    @Test("Committed keywords refresh an open search while embedding is still blocked", .timeLimit(.minutes(1)))
    func partialResults() async throws {
        _ = try store.write("Docs/Plan.md", "roadmap")
        let files = LocalFiles(directory: directory)
        let started = AsyncStream<Void>.makeStream()
        let hold = AsyncStream<Void>.makeStream()
        defer { hold.continuation.finish() }
        files.useEncoder(
            FileEncoder(
                revision: "test",
                documents: { texts in
                    started.continuation.finish()
                    for await _ in hold.stream {}
                    return texts.map { _ in [1] }
                }, query: { _ in [1] }))
        files.add(docs)
        let before = files.resultsRevision
        for await _ in started.stream {}
        #expect(files.resultsRevision > before)
        #expect(try await files.search("roadmap", byMeaning: false).count == 1)
        hold.continuation.finish()
        await files.wait()
    }

    @Test("Vectors survive refresh and an exact filename beats a semantic match")
    func semantic() async throws {
        _ = try store.write("Docs/Menu.md", "croissants")
        _ = try store.write("Docs/Bakery.txt", "business")
        let batches = Mutex(0)
        let files = LocalFiles(directory: directory)
        files.useEncoder(
            FileEncoder(
                revision: "fixture",
                documents: { texts in
                    batches.withLock { $0 += 1 }
                    return texts.map { $0.contains("croissants") ? [1, 0] : [0, 1] }
                }, query: { _ in [1, 0] }))
        files.add(docs)
        await files.wait()
        #expect(try await files.search("pastry").map(\.url.lastPathComponent) == ["Menu.md"])
        #expect(try await files.search("bakery").first?.url.lastPathComponent == "Bakery.txt")
        files.refresh()
        await files.wait()
        #expect(batches.withLock { $0 } == 1)
        _ = try store.write("Docs/Menu.md", "cake")
        files.refresh()
        await files.wait()
        #expect(try await files.search("pastry").isEmpty)
        #expect(batches.withLock { $0 } == 2)
    }

    @Test("A project can be found by a recent source edit even when the folder is old")
    func projectDate() async throws {
        let src = try store.write("Docs/Canvas/Sources/Square.swift", "struct Square {}")
        let marker = try store.write("Docs/Canvas/Package.swift")
        let yesterday = try #require(Calendar.current.date(byAdding: .day, value: -1, to: Date()))
        let old = Date(timeIntervalSince1970: 100)
        try FileManager.default.setAttributes([.modificationDate: yesterday], ofItemAtPath: src.path)
        for url in [marker, marker.deletingLastPathComponent()] {
            try FileManager.default.setAttributes([.modificationDate: old], ofItemAtPath: url.path)
        }
        let files = LocalFiles(directory: directory)
        files.add(docs)
        await files.wait()
        #expect(
            try await files.search("the project I was working on yesterday").map(\.url.lastPathComponent) == ["Canvas"])
    }

    @Test("Replacing the encoder invalidates old vectors, and exact search survives an encoder failure")
    func encoderChange() async throws {
        _ = try store.write("Docs/Garden.txt", "herbs")
        let files = LocalFiles(directory: directory)
        files.useEncoder(
            FileEncoder(revision: "first", documents: { texts in texts.map { _ in [1] } }, query: { _ in [1] }))
        files.add(docs)
        await files.wait()
        #expect(try await !files.search("basil").isEmpty)
        files.useEncoder(
            FileEncoder(revision: "second", documents: { _ in throw CancellationError() }, query: { _ in [1] }))
        await files.wait()
        #expect(files.status == .keywords(2))
        #expect(try await files.search("basil").isEmpty)
        #expect(try await files.search("herbs").count == 1)
    }

    #if os(macOS)
        @Test("Text in PDFs and rich text documents can be found by exact words")
        func documents() async throws {
            let pdf = try store.write("Docs/Example.pdf")
            let consumer = try #require(CGDataConsumer(url: pdf as CFURL))
            var bounds = CGRect(x: 0, y: 0, width: 400, height: 300)
            let context = try #require(CGContext(consumer: consumer, mediaBox: &bounds, nil))
            context.beginPDFPage(nil)
            context.textPosition = CGPoint(x: 30, y: 150)
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: "Hummingbird habitat"))
            CTLineDraw(line, context)
            context.endPDFPage()
            context.closePDF()
            _ = try store.write("Docs/Brief.rtf", #"{\rtf1\ansi Meadowlark}"#)
            let files = LocalFiles(directory: directory)
            files.add(docs)
            await files.wait()
            #expect(try await files.search("hummingbird PDF").map(\.url.lastPathComponent) == ["Example.pdf"])
            #expect(try await files.search("meadowlark").map(\.url.lastPathComponent) == ["Brief.rtf"])
        }
    #endif

    @Test("Direct file requests stay distinct from app, web and multi-step requests")
    func routes() {
        for task in [
            "find my invoice from last month", "find the garden project", "show me my PDF about rates",
            "open my receipts folder", "search my files for meeting notes", "find a lease on my Mac",
        ] {
            #expect(FileRequest.parse(task) != nil, "\(task)")
        }
        for task in [
            "open Claude Code", "open my PDF viewer", "open my file manager", "find my phone",
            "search the web for a file", "open the app for PDFs",
            "find flights to Tokyo", "find my project then delete it", "open ~/Work/Notes.txt",
        ] {
            #expect(FileRequest.parse(task) == nil, "\(task)")
        }
    }
}

extension LocalFilesTests {
    @Test("Apps only survives off and restart without selecting any file or photo sources")
    func appsOnly() async {
        let files = LocalFiles(directory: directory)
        #expect(!files.hasSetup)
        #expect(files.setEnabled(true))
        #expect(files.setEnabled(false))
        await files.wait()
        let restarted = LocalFiles(directory: directory)
        #expect(restarted.hasSetup)
        #expect(!restarted.canResume(hasModel: false))
        #expect(restarted.canResume(hasModel: true))
        #expect(!restarted.enabled)
        #expect(restarted.setEnabled(true))
        await restarted.wait()
        #expect(!restarted.configured)
        #expect(!restarted.includesPhotos)
        #expect(restarted.folders.isEmpty)
        restarted.clear()
        await restarted.wait()
        #expect(!restarted.hasSetup)
    }

    @Test("Removing the last source preserves setup and only keeps search on with an app model")
    func lastSource() async throws {
        _ = try store.write("Docs/Plans.md")
        let files = LocalFiles(directory: directory, photos: nil)
        files.add(docs)
        files.remove(docs, keepApps: true)
        await files.wait()
        #expect(files.enabled && files.hasSetup && !files.configured)
        files.includePhotos(true)
        files.includePhotos(false, keepApps: true)
        await files.wait()
        #expect(files.enabled && !files.configured)
        files.add(docs)
        files.remove(docs)
        await files.wait()
        let restarted = LocalFiles(directory: directory, photos: nil)
        await restarted.wait()
        #expect(!restarted.enabled && restarted.hasSetup && !restarted.configured)
        #expect(!restarted.canResume(hasModel: false))
    }

    @Test("Off hides results and stops monitoring across restart. Pause keeps results and Clear forgets them")
    func offAndOn() async throws {
        _ = try store.write("Docs/Plans.md", "cinnamon")
        _ = try store.write("Docs/Hidden/Private.md", "cinnamon")
        let files = LocalFiles(directory: directory)
        #expect(!files.enabled)
        files.startWatching()
        files.add(docs)
        files.add(docs.appending(path: "Hidden"), excluding: true)
        await files.wait()
        files.togglePause()
        await files.wait()
        let found = try #require(try await files.search("cinnamon").first)
        #expect(files.canReveal(found))
        #expect(files.setEnabled(false))
        await files.wait()
        #expect(!files.canReveal(found))
        #expect(try await files.search("cinnamon").isEmpty)
        #expect(!files.monitoring)
        let restarted = LocalFiles(directory: directory)
        restarted.startWatching()
        restarted.refreshIfIdle()
        await restarted.wait()
        #expect(!restarted.enabled)
        #expect(!restarted.monitoring)
        #expect(restarted.configured)
        #expect(restarted.exclusions.count == 1)
        #expect(try await restarted.search("cinnamon").isEmpty)
        #expect(FileManager.default.fileExists(atPath: directory.appending(path: "Files.sqlite").path))
        #expect(restarted.setEnabled(true))
        await restarted.wait()
        #expect(restarted.paused)
        #expect(!restarted.monitoring)
        #expect(try await restarted.search("cinnamon").count == 1)
        restarted.setEnabled(false)
        restarted.clear()
        await restarted.wait()
        #expect(!restarted.configured)
        #expect(!FileManager.default.fileExists(atPath: directory.appending(path: "Files.sqlite").path))
    }
}
