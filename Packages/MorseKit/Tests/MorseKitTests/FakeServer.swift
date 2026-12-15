import Foundation
import Network
import Synchronization

/// A web server on this Mac (127.0.0.1, a free port) that answers every request with one
/// reply sent in timed pieces, the way a model streams. For the assistant's adapters and
/// timings: no request ever leaves the Mac.
final class FakeServer: Sendable {
    /// One piece of the reply's body, sent `after` the previous one.
    struct Piece: Sendable {
        var after: Duration
        var data: Data

        init(after: Duration, text: String) {
            self.after = after
            data = Data(text.utf8)
        }

        init(after: Duration, data: Data) {
            self.after = after
            self.data = data
        }
    }

    /// How the body is sent. `chunked`: in HTTP chunks, as Fish Audio streams audio, so a
    /// reply that stops early (`cutOff`: the connection is reset) is seen as cut off.
    struct Body: Sendable {
        var type = "text/event-stream"
        var chunked = false
        var cutOff = false
    }

    private let listener: NWListener
    private let status: Int
    private let pieces: [Piece]
    private let body: Body
    private let received = Mutex<[(head: String, body: Data)]>([])

    init(status: Int = 200, pieces: [Piece], body: Body = Body()) throws {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        listener = try NWListener(using: parameters)
        self.status = status
        self.pieces = pieces
        self.body = body
    }

    /// Server-sent events, one `data:` line per piece, each `after` apart.
    convenience init(events: [String], every gap: Duration = .zero, first: Duration = .zero, status: Int = 200) throws {
        var pieces = events.enumerated().map { index, event in
            Piece(after: index == 0 ? first : gap, text: "data: \(event)\n\n")
        }
        pieces.append(Piece(after: .zero, text: "data: [DONE]\n\n"))
        try self.init(status: status, pieces: pieces)
    }

    /// Starts listening; returns its address, e.g. http://127.0.0.1:52011/v1.
    func start() async throws -> URL {
        listener.newConnectionHandler = { [self] connection in
            connection.start(queue: .global())
            read(connection, buffer: Data())
        }
        let ready = AsyncStream<UInt16?> { continuation in
            listener.stateUpdateHandler = { [listener] state in
                switch state {
                case .ready: continuation.yield(listener.port?.rawValue)
                case .failed, .cancelled: continuation.yield(nil)
                default: break
                }
            }
        }
        listener.start(queue: .global())
        for await port in ready {
            guard let port else { break }
            return URL(string: "http://127.0.0.1:\(port)/v1")!
        }
        throw URLError(.cannotConnectToHost)
    }

    func stop() { listener.cancel() }

    /// Every request so far: its head (request line and headers) and body.
    var requests: [(head: String, body: Data)] { received.withLock { $0 } }

    /// The last request's body as JSON.
    var lastJSON: [String: Any] {
        (requests.last.flatMap { try? JSONSerialization.jsonObject(with: $0.body) } as? [String: Any]) ?? [:]
    }

    private func read(_ connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) { [self] data, _, done, error in
            var buffer = buffer
            if let data { buffer.append(data) }
            if let end = buffer.range(of: Data("\r\n\r\n".utf8)) {
                let head = String(decoding: buffer[..<end.lowerBound], as: UTF8.self)
                let length =
                    head.split(separator: "\r\n").first { $0.lowercased().hasPrefix("content-length:") }
                    .flatMap { Int($0.split(separator: ":")[1].trimmingCharacters(in: .whitespaces)) } ?? 0
                let body = buffer[end.upperBound...]
                if body.count >= length {
                    received.withLock { $0.append((head, Data(body.prefix(length)))) }
                    Task { await reply(on: connection) }
                    return
                }
            }
            if done || error != nil { connection.cancel() } else { read(connection, buffer: buffer) }
        }
    }

    private func reply(on connection: NWConnection) async {
        let reason = status == 200 ? "OK" : "Error"
        let type = status == 200 ? body.type : "application/json"
        let chunked = body.chunked ? "Transfer-Encoding: chunked\r\n" : ""
        send(
            "HTTP/1.1 \(status) \(reason)\r\nContent-Type: \(type)\r\n\(chunked)Connection: close\r\n\r\n",
            on: connection)
        for piece in pieces {
            // timing-ok: paces the fake server's reply
            if piece.after > .zero { try? await Task.sleep(for: piece.after) }
            if body.chunked {
                send(String(piece.data.count, radix: 16) + "\r\n", on: connection)
                send(piece.data, on: connection)
                send("\r\n", on: connection)
            } else {
                send(piece.data, on: connection)
            }
        }
        if body.cutOff {
            // Dropped, not closed: the connection is reset mid-reply.
            try? await Task.sleep(for: .milliseconds(20))  // timing-ok: paces the fake server's reply
            return connection.forceCancel()
        }
        if body.chunked { send("0\r\n\r\n", on: connection) }
        connection.send(content: nil, isComplete: true, completion: .contentProcessed { _ in connection.cancel() })
    }

    private func send(_ text: String, on connection: NWConnection) {
        send(Data(text.utf8), on: connection)
    }

    private func send(_ data: Data, on connection: NWConnection) {
        connection.send(content: data, completion: .idempotent)
    }
}
