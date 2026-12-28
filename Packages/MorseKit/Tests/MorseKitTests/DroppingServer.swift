import Foundation
import Network
import Synchronization

/// Serves one file with ranges, as Hugging Face does: a redirect first, then the bytes.
final class DroppingServer: Sendable {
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
        var used: Set<Int> = []
        var sent = 0
        var moved: String?
        var waiting: [(stop: Int, connection: NWConnection)] = []
    }

    private let listener: NWListener
    private let body: Data
    private let addressesExpire: Bool
    private let reply: @Sendable (_ request: Int, _ start: Int) -> Reply
    private let state = Mutex(State())

    init(
        _ body: Data, addressesExpire: Bool = false, reply: @escaping @Sendable (Int, Int) -> Reply
    ) async throws {
        self.body = body
        self.addressesExpire = addressesExpire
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
            let (count, moved) = state.withLock { state in
                state.redirects += 1
                return (state.redirects, state.redirects > 1 ? state.moved : nil)
            }
            return finish("302 Found", ["Location: \(moved ?? "/cdn/\(count)")"], Data(), length: 0, on: connection)
        }
        let address = head.firstMatch(of: /\/cdn\/(\d+)/).flatMap { Int($0.1) } ?? 0
        let fresh = state.withLock { $0.used.insert(address).inserted }
        guard fresh || !addressesExpire else { return finish("403 Expired", [], Data(), length: 0, on: connection) }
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
