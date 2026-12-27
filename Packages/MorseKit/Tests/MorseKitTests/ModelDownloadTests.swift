import Foundation
import Network
import Synchronization
import Testing

@testable import MorseModels
@testable import MorseSpeech

/// Downloads from a server on this Mac that drops the connection or answers wrongly.
@Suite struct ModelDownloadTests {
    private let scratch = TestFolder()
    private var folder: URL { scratch.url.appending(path: "model") }
    private var partials: URL { scratch.url.appending(path: "partials") }
    private let body = Data((0..<1_000_000).map { UInt8(truncatingIfNeeded: $0 &* 31 >> 3) })

    private func download(_ server: DroppingServer, pauses: Log<Int> = Log()) throws -> ModelDownload {
        try FileManager.default.createDirectory(at: partials, withIntermediateDirectories: true)
        var download = ModelDownload(repo: "r/m", revision: "pin", files: [.init(path: "m.bin", size: body.count)])
        download.source.host = server.url
        download.source.follows = { $0?.host() == "127.0.0.1" }
        download.source.partials = partials
        download.source.pause = { pauses.add($0) }
        return download
    }

    private var landed: Data? { try? Data(contentsOf: folder.appending(path: "m.bin")) }
    private var left: [String] { (try? FileManager.default.contentsOfDirectory(atPath: partials.path)) ?? [] }
    private let leftover = "Morse-pin-m.bin.partial"

    @Test("A dropped connection continues where it stopped, through a new redirect, and progress never drops")
    func resumes() async throws {
        let server = try await DroppingServer(body) { _, start in
            .init(stop: [0: 100_000, 100_000: 500_000, 500_000: 900_000][start])
        }
        let (progress, pauses) = (Log<Double>(), Log<Int>())
        try await download(server, pauses: pauses).run(into: folder) {
            progress.add($0)
            server.has($0)
        }
        #expect(landed == body)
        #expect(server.starts == [0, 100_000, 500_000, 900_000])
        #expect(server.redirects == 4)
        #expect(server.sent == body.count)
        #expect(pauses.all == [1, 2, 4])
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
        let pauses = Log<Int>()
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
        let pauses = Log<Int>()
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
            repo: "r/m", revision: "pin", folder: "model",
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

    @Test("Two downloads of one file at once never write to the same partial")
    func locked() throws {
        try FileManager.default.createDirectory(at: partials, withIntermediateDirectories: true)
        let first = try PartialFile(named: leftover, in: partials)
        let second = try PartialFile(named: leftover, in: partials)
        #expect(first.reusable && !second.reusable)
        #expect(left.count == 2)
    }
}

private final class Log<Value: Sendable>: Sendable {
    private let values = Mutex<[Value]>([])
    var all: [Value] { values.withLock { $0 } }
    func add(_ value: Value) { values.withLock { $0.append(value) } }
}

/// Serves one file with ranges, as Hugging Face does: a redirect first, then the bytes.
private final class DroppingServer: Sendable {
    struct Reply: Sendable {
        /// The byte to hang up at, once the client has it (`has`). Nil sends everything.
        var stop: Int?
        var status: Int?
        var range: String?
        var etag = "\"one\""
    }

    private struct State {
        var starts: [Int] = []
        var redirects = 0
        var sent = 0
        var moved: String?
        var waiting: [(stop: Int, connection: NWConnection)] = []
    }

    private let listener: NWListener
    private let body: Data
    private let reply: @Sendable (_ request: Int, _ start: Int) -> Reply
    private let state = Mutex(State())

    init(_ body: Data, reply: @escaping @Sendable (Int, Int) -> Reply) async throws {
        self.body = body
        self.reply = reply
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        listener = try NWListener(using: parameters)
        listener.newConnectionHandler = { [weak self] connection in
            connection.start(queue: .global())
            self?.read(connection)
        }
        let ready = AsyncStream<Bool> { [listener] stream in
            listener.stateUpdateHandler = { state in
                switch state {
                case .ready: stream.yield(true)
                case .failed, .cancelled: stream.yield(false)
                default: break
                }
            }
        }
        listener.start(queue: .global())
        for await started in ready {
            guard started else { throw URLError(.cannotConnectToHost) }
            break
        }
    }

    deinit { stop() }

    var url: URL { URL(string: "http://127.0.0.1:\(listener.port!.rawValue)")! }
    var starts: [Int] { state.withLock { $0.starts } }
    var redirects: Int { state.withLock { $0.redirects } }
    /// Body bytes sent, over every request.
    var sent: Int { state.withLock { $0.sent } }

    /// The client's progress: hangs up on a request whose bytes have all arrived.
    func has(_ progress: Double) {
        let received = Int((progress * Double(body.count)).rounded())
        state.withLock { state in
            for one in state.waiting where one.stop <= received { one.connection.cancel() }
            state.waiting.removeAll { $0.stop <= received }
        }
    }

    /// Every redirect after the first goes here.
    func moveAfterFirst(to address: String) { state.withLock { $0.moved = address } }

    func stop() {
        listener.cancel()
        state.withLock { $0.waiting.forEach { $0.connection.cancel() } }
    }

    private func read(_ connection: NWConnection, _ buffer: Data = Data()) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 1 << 16) { [weak self] data, _, done, error in
            let buffer = buffer + (data ?? Data())
            let head = String(decoding: buffer, as: UTF8.self)
            if head.hasSuffix("\r\n\r\n") {
                self?.answer(head, on: connection)
            } else if done || error != nil {
                connection.cancel()
            } else {
                self?.read(connection, buffer)
            }
        }
    }

    private func answer(_ head: String, on connection: NWConnection) {
        guard head.hasPrefix("GET /cdn") else {
            let place = state.withLock { state in
                state.redirects += 1
                return state.redirects > 1 ? state.moved : nil
            }
            return finish("302 Found", ["Location: \(place ?? "/cdn")"], Data(), length: 0, on: connection)
        }
        let start = head.firstMatch(of: /(?i)range: bytes=(\d+)-/).flatMap { Int($0.1) } ?? 0
        let request = state.withLock { state in
            state.starts.append(start)
            return state.starts.count - 1
        }
        let reply = reply(request, start)
        let status = reply.status ?? (start > 0 ? 206 : 200)
        guard status < 300 else { return finish("\(status) No", [], Data(), length: 0, on: connection) }
        let first = status == 206 ? start : 0
        let piece = body[first..<max(first, reply.stop ?? body.count)]
        state.withLock { $0.sent += piece.count }
        var headers = ["ETag: \(reply.etag)"]
        if status == 206 {
            headers.append("Content-Range: \(reply.range ?? "bytes \(first)-\(body.count - 1)/\(body.count)")")
        }
        finish(
            "\(status) OK", headers, piece, length: body.count - first, stop: piece.isEmpty ? nil : reply.stop,
            on: connection)
    }

    private func finish(
        _ status: String, _ headers: [String], _ body: Data, length: Int, stop: Int? = nil,
        on connection: NWConnection
    ) {
        let lines = ["HTTP/1.1 \(status)", "Content-Length: \(length)", "Connection: close"] + headers
        let data = Data((lines.joined(separator: "\r\n") + "\r\n\r\n").utf8) + body
        if let stop {
            state.withLock { $0.waiting.append((stop, connection)) }
            return connection.send(content: data, completion: .idempotent)
        }
        connection.send(
            content: data, contentContext: .finalMessage, isComplete: true,
            completion: .contentProcessed { _ in connection.cancel() })
    }
}
