import Foundation
import Synchronization
import Testing

@testable import MorseModels
@testable import MorseSpeech

/// Downloads from a server on this Mac that drops the connection or answers wrongly.
@Suite struct ModelDownloadTests {
    private static let pin = String(repeating: "a", count: 40)
    private let scratch = TestFolder()
    private var folder: URL { scratch.url.appending(path: "model") }
    private var partials: URL { scratch.url.appending(path: "partials") }
    private let body = Data((0..<1_000_000).map { UInt8(truncatingIfNeeded: $0 &* 31 >> 3) })

    private func download(_ server: DroppingServer, pauses: Log<Duration> = Log()) throws -> ModelDownload {
        try FileManager.default.createDirectory(at: partials, withIntermediateDirectories: true)
        var download = ModelDownload(repo: "r/m", revision: Self.pin, files: [.init(path: "m.bin", size: body.count)])
        download.source.host = server.url
        download.source.follows = { $0?.host() == "127.0.0.1" }
        download.source.partials = partials
        download.source.pause = { pauses.add($0) }
        // Nothing here depends on real time, however slow the machine.
        let start = SuspendingClock.now
        download.source.now = { start }
        download.source.stall = 3600
        return download
    }

    private var landed: Data? { try? Data(contentsOf: folder.appending(path: "m.bin")) }
    private var left: [String] { (try? FileManager.default.contentsOfDirectory(atPath: partials.path)) ?? [] }
    private var leftover: String { "Morse-\(Self.pin)-m.bin.partial" }

    @Test("A dropped connection continues where it stopped, through a new redirect, and progress never drops")
    func resumes() async throws {
        let server = try await DroppingServer(body) { _, start in
            .init(stop: [0: 100_000, 100_000: 500_000, 500_000: 900_000][start])
        }
        let (progress, pauses) = (Log<Double>(), Log<Duration>())
        try await download(server, pauses: pauses).run(into: folder) {
            progress.add($0)
            server.has($0)
        }
        #expect(landed == body)
        #expect(server.starts == [0, 100_000, 500_000, 900_000])
        #expect(server.redirects == 4)
        #expect(server.sent == body.count)
        #expect(pauses.all == Array(repeating: ModelDownload.waits[0], count: 3))
        #expect(progress.all == progress.all.sorted() && progress.all.last == 1)
        #expect(left.isEmpty)
    }

    enum Odd: CaseIterable { case ignoresRange, wrongRange, wrongTotal, changedETag, unsatisfiable }

    @Test("An answer that doesn't continue the file starts it over once", arguments: Odd.allCases)
    func startsOver(odd: Odd) async throws {
        let size = body.count
        let server = try await DroppingServer(body) { request, start in
            guard request == 1 else { return .init(stop: request == 0 ? 600_000 : nil) }
            return switch odd {
            case .ignoresRange: .init(status: 200)
            case .wrongRange: .init(range: "bytes 0-\(size - 1)/\(size)")
            case .wrongTotal: .init(range: "bytes \(start)-\(size)/\(size + 1)")
            case .changedETag: .init(etag: "\"other\"")
            case .unsatisfiable: .init(status: 416)
            }
        }
        let progress = Log<Double>()
        try await download(server).run(into: folder) {
            progress.add($0)
            server.has($0)
        }
        #expect(landed == body)
        #expect(server.starts == (odd == .ignoresRange ? [0, 600_000] : [0, 600_000, 0]))
        #expect(progress.all == progress.all.sorted() && progress.all.last == 1)
        #expect(left.isEmpty)
    }

    @Test("Retries stop after five, and the next try continues from what arrived")
    func bounded() async throws {
        let server = try await DroppingServer(body) { request, _ in .init(stop: request < 6 ? 300_000 : nil) }
        let pauses = Log<Duration>()
        let download = try download(server, pauses: pauses)
        await #expect(throws: URLError.self) { try await download.run(into: folder) { server.has($0) } }
        #expect(server.starts == [0] + Array(repeating: 300_000, count: 5))
        #expect(pauses.all == ModelDownload.waits)
        #expect(landed == nil && left == [leftover])
        try await download.run(into: folder) { _ in }
        #expect(server.starts.last == 300_000)
        #expect(landed == body && left.isEmpty)
    }

    @Test("No connection at all, or an HTTP error, fails at once")
    func failsAtOnce() async throws {
        let server = try await DroppingServer(body) { _, _ in .init(status: 503) }
        let pauses = Log<Duration>()
        let download = try download(server, pauses: pauses)
        await #expect(throws: ModelDownload.Failed(file: "m.bin", status: 503)) {
            try await download.run(into: folder) { _ in }
        }
        #expect(server.starts == [0])
        server.stop()
        await #expect(throws: URLError.self) { try await download.run(into: folder) { _ in } }
        #expect(pauses.all.isEmpty && left.isEmpty)
    }

    @Test("A resumed request can't be redirected off the allowed hosts")
    func redirect() async throws {
        let server = try await DroppingServer(body) { request, _ in
            request == 0 ? .init(stop: 300_000) : .init()
        }
        server.moveAfterFirst(to: "http://localhost:1/cdn")
        await #expect(throws: ModelDownload.Failed(file: "m.bin", status: 302)) {
            try await download(server).run(into: folder) { server.has($0) }
        }
        #expect(server.starts == [0])
    }

    @Test("Cancelling leaves nothing behind")
    func cancelled() async throws {
        let server = try await DroppingServer(body) { _, _ in .init(stop: 300_000) }
        let download = try download(server)
        let (arriving, arrived) = AsyncStream.makeStream(of: Void.self)
        let task = Task { [folder] in try await download.run(into: folder) { _ in arrived.yield() } }
        for await _ in arriving { break }
        #expect(left == [leftover])
        task.cancel()
        await #expect(throws: (any Error).self) { try await task.value }
        #expect(landed == nil && left.isEmpty)
    }

    @Test("Damaged leftovers fail the hash once, are gone, and the next try starts clean")
    func damaged() async throws {
        let server = try await DroppingServer(body) { _, _ in .init() }
        let download = try download(server)
        try Data(repeating: 0, count: 400_000).write(to: partials.appending(path: leftover))
        let good = scratch.url.appending(path: "good.bin")
        try body.write(to: good)
        let pinned = PinnedModel(
            repo: "r/m", revision: Self.pin, folder: "model",
            files: ["m.bin": .init(body.count, PinnedModel.sha256(of: good)!)])
        await #expect(throws: ModelDidntMatch.self) {
            try await CohereSpeech.prepare(pinned, in: folder, model: "Test") { _ in
                try await download.run(into: folder) { _ in }
            }
        }
        #expect(landed == nil && left.isEmpty)
        try await CohereSpeech.prepare(pinned, in: folder, model: "Test") { _ in
            try await download.run(into: folder) { _ in }
        }
        #expect(server.starts == [400_000, 0])
        #expect(landed == body)
    }

    @Test("Two downloads of one model at once both finish with the right file")
    func together() async throws {
        let server = try await DroppingServer(body) { request, _ in .init(stop: request < 2 ? 500_000 : nil) }
        let download = try download(server)
        let other = scratch.url.appending(path: "other")
        // The first has its half before the second starts, so they really overlap.
        let (half, halfway) = AsyncStream.makeStream(of: Void.self)
        let first = Task { [folder] in
            try await download.run(into: folder) { if $0 >= 0.5 { halfway.yield() } }
        }
        for await _ in half { break }
        try await download.run(into: other) { server.has($0) }
        try await first.value
        #expect(landed == body)
        #expect(try Data(contentsOf: other.appending(path: "m.bin")) == body)
        #expect(left.isEmpty)
    }

    @Test("A leftover longer than the file starts over")
    func tooLong() async throws {
        let server = try await DroppingServer(body) { _, _ in .init() }
        let download = try download(server)
        try Data(repeating: 1, count: body.count + 5).write(to: partials.appending(path: leftover))
        try await download.run(into: folder) { _ in }
        #expect(server.starts == [0] && landed == body && left.isEmpty)
    }

    @Test("Each resume asks for a new CDN address, because the last one has expired")
    func expired() async throws {
        let server = try await DroppingServer(body, addressesExpire: true) { request, _ in
            .init(stop: request == 0 ? 500_000 : nil)
        }
        try await download(server).run(into: folder) { server.has($0) }
        #expect(server.starts == [0, 500_000] && landed == body)
    }

    @Test("A connection that brings next to nothing each time doesn't go on for ever")
    func trickle() async throws {
        let server = try await DroppingServer(body) { _, start in .init(stop: start + 1000) }
        let pauses = Log<Duration>()
        await #expect(throws: URLError.self) {
            try await download(server, pauses: pauses).run(into: folder) { server.has($0) }
        }
        #expect(pauses.all == ModelDownload.waits)
    }

    @Test("Silence adds up over connections that bring only a little, until patience runs out")
    func silent() async throws {
        let server = try await DroppingServer(body) { request, _ in .init(stop: 1000 * (request + 1)) }
        let clock = Mutex(SuspendingClock.now)
        var download = try download(server)
        download.source.now = { clock.withLock { $0 } }
        // Each connection brings 1000 bytes, then nothing for 30 s.
        await #expect(throws: URLError.self) {
            try await download.run(into: folder) {
                clock.withLock { $0 += .seconds(30) }
                server.has($0)
            }
        }
        #expect(server.starts == [0, 1000] && left == [leftover])
    }

    @Test("The next try continues even while URLSession still holds the last request")
    func held() async throws {
        let server = try await DroppingServer(body) { request, _ in .init(stop: request < 6 ? 300_000 : nil) }
        var download = try download(server)
        let requests = Requests()
        download.source.session = URLSession(configuration: .ephemeral, delegate: requests, delegateQueue: nil)
        await #expect(throws: URLError.self) {
            try await download.run(into: folder) {
                requests.hold()
                server.has($0)
            }
        }
        #expect(!requests.held.isEmpty)
        try await download.run(into: folder) { _ in }
        #expect(server.starts.last == 300_000)
        #expect(landed == body && left.isEmpty)
    }

    @Test("A closed partial file is free at once, even while a helper that is starting has a copy of it")
    func closedWhileSpawning() throws {
        try FileManager.default.createDirectory(at: partials, withIntermediateDirectories: true)
        let first = try PartialFile(named: leftover, in: partials)
        try first.append(body.prefix(1000))
        // Until it becomes its own program, a new child process has every file this one has open.
        let path = partials.resolvingSymlinksInPath().appending(path: leftover).path
        let copies = (0..<getdtablesize()).filter { file in
            var name = [UInt8](repeating: 0, count: Int(MAXPATHLEN))
            return fcntl(file, F_GETPATH, &name) == 0
                && URL(filePath: String(decoding: name.prefix { $0 != 0 }, as: UTF8.self)).resolvingSymlinksInPath()
                    .path == path
        }.map { dup($0) }
        defer { for copy in copies { close(copy) } }
        try #require(copies.count == 1)
        first.close()
        let next = try PartialFile(named: leftover, in: partials)
        #expect(next.reusable && next.size == 1000)
    }

    @Test("Too little space fails before downloading, and gives back what was there")
    func noSpace() async throws {
        let server = try await DroppingServer(body) { _, _ in .init() }
        var download = try download(server)
        try body.prefix(400_000).write(to: partials.appending(path: leftover))
        let needed = body.count - 400_000
        download.source.free = { _ in needed - 1 }
        await #expect(throws: CocoaError.self) { try await download.run(into: folder) { _ in } }
        #expect(server.starts.isEmpty && left.isEmpty)
        try body.prefix(400_000).write(to: partials.appending(path: leftover))
        download.source.free = { _ in needed }
        try await download.run(into: folder) { _ in }
        #expect(server.starts == [400_000] && landed == body)
    }

    @Test("Cleanup removes only Morse's own old, replaced or orphaned partial files")
    func cleanup() throws {
        let files = FileManager.default
        try files.createDirectory(at: partials, withIntermediateDirectories: true)
        let replaced = "Morse-\(String(repeating: "b", count: 40))-m.bin.partial"
        let old = "Morse-\(Self.pin)-old.bin.partial"
        let busy = "Morse-\(Self.pin)-busy.bin.partial"
        let orphan = "Morse-\(UUID().uuidString).partial"
        // Close, but not names Morse makes.
        let others = ["m.partial", "Morse-notes.partial", "Morse-\(Self.pin)-m.bin", "x\(replaced)"]
        let link = "Morse-\(String(repeating: "c", count: 40))-link.partial"
        let folderName = "Morse-\(String(repeating: "d", count: 40))-folder.partial"
        for name in [replaced, old, orphan, leftover] + others { try body.write(to: partials.appending(path: name)) }
        let target = try scratch.write("precious", "mine")
        try files.createSymbolicLink(at: partials.appending(path: link), withDestinationURL: target)
        try files.createDirectory(at: partials.appending(path: folderName), withIntermediateDirectories: true)
        let writing = try PartialFile(named: busy, in: partials)
        let past = Date.now.addingTimeInterval(-PartialFile.keptFor - 60)
        for name in [old, busy] + others {
            try files.setAttributes([.modificationDate: past], ofItemAtPath: partials.appending(path: name).path)
        }
        #expect(PartialFile.removeStale(in: partials, revisions: [Self.pin], sparing: []) == 3)
        #expect(Set(left) == Set(others + [leftover, busy, link, folderName]))
        #expect(files.fileExists(atPath: target.path))
        // Before a download, its own old partial is kept: it's about to be used.
        withExtendedLifetime(writing) {}
        try files.setAttributes([.modificationDate: past], ofItemAtPath: partials.appending(path: leftover).path)
        #expect(PartialFile.removeStale(in: partials, sparing: [leftover, busy]) == 0)
        #expect(PartialFile.removeStale(in: partials, sparing: [busy]) == 1)
    }
}

private final class Log<Value: Sendable>: Sendable {
    private let values = Mutex<[Value]>([])
    var all: [Value] { values.withLock { $0 } }
    func add(_ value: Value) { values.withLock { $0.append(value) } }
}

/// Keeps each request's delegate after it finishes, as URLSession can on a busy Mac.
private final class Requests: NSObject, URLSessionTaskDelegate, Sendable {
    private let state = Mutex<(last: URLSessionTask?, held: [any URLSessionTaskDelegate])>((nil, []))
    var held: [any URLSessionTaskDelegate] { state.withLock { $0.held } }

    func hold() {
        state.withLock { state in
            if let delegate = state.last?.delegate { state.held.append(delegate) }
        }
    }

    func urlSession(_ session: URLSession, didCreateTask task: URLSessionTask) {
        state.withLock { $0.last = task }
    }
}
