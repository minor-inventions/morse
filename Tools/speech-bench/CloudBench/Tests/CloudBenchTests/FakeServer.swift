import CryptoKit
import Foundation
@preconcurrency import Network
import Synchronization

/// A stand-in for every provider, on 127.0.0.1: HTTP/1.1 (replies whole, or streamed in
/// chunks with pauses between) and WebSockets (frames read and written by hand, so a test sees
/// exactly what the adapter sent). Each test scripts the replies.
final class FakeServer: Sendable {
    struct Request: Sendable {
        var method: String
        var path: String
        var query: [URLQueryItem]
        /// Header names lowercased.
        var headers: [String: String]
        var body: Data
        var raw: String

        func values(_ name: String) -> [String] { query.filter { $0.name == name }.compactMap(\.value) }
        var json: [String: Any] { (try? JSONSerialization.jsonObject(with: body) as? [String: Any]) ?? [:] }
        var bodyText: String { String(decoding: body, as: UTF8.self) }
    }

    enum Reply: Sendable {
        /// Status, headers, and the body in pieces: one piece is sent whole with a length,
        /// more are sent chunked, `pause` apart.
        case http(status: Int, headers: [String: String] = [:], body: [Data], pause: Duration = .zero)
        /// Accept a WebSocket upgrade and hand the socket to the script.
        case socket(@Sendable (Socket) async throws -> Void)
    }

    private let listener: NWListener
    private let queue = DispatchQueue(label: "fake-server")
    private final class Log: Sendable {
        let requests = Mutex<[Request]>([])
    }
    private let log = Log()
    let port: UInt16

    var requests: [Request] { log.requests.withLock { $0 } }
    var http: URL { URL(string: "http://127.0.0.1:\(port)")! }
    var ws: URL { URL(string: "ws://127.0.0.1:\(port)")! }

    init(_ handler: @escaping @Sendable (Request) -> Reply) async throws {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        let listener = try NWListener(using: parameters)
        self.listener = listener
        let queue = self.queue
        let log = self.log
        listener.newConnectionHandler = { connection in
            connection.start(queue: queue)
            let wire = Wire(connection)
            Task {
                do {
                    while let request = try await wire.readRequest() {
                        log.requests.withLock { $0.append(request) }
                        switch handler(request) {
                        case .http(let status, let headers, let body, let pause):
                            try await wire.respond(status: status, headers: headers, body: body, pause: pause)
                        case .socket(let script):
                            try await wire.upgrade(request)
                            let socket = Socket(wire)
                            try? await script(socket)
                            await socket.close()
                            return
                        }
                    }
                } catch {}
                connection.cancel()
            }
        }
        port = try await withCheckedThrowingContinuation { continuation in
            let resumed = Mutex(false)
            listener.stateUpdateHandler = { [listener] state in
                let first = resumed.withLock { done in
                    defer { done = true }
                    return !done
                }
                guard first else { return }
                switch state {
                case .ready: continuation.resume(returning: listener.port!.rawValue)
                case .failed(let error): continuation.resume(throwing: error)
                default: resumed.withLock { $0 = false }
                }
            }
            listener.start(queue: queue)
        }
    }

    deinit { listener.cancel() }

    /// One accepted WebSocket, server side.
    final class Socket: Sendable {
        enum Frame: Sendable, Equatable {
            case text(String)
            case binary(Data)
        }

        private let wire: Wire
        private let seen = Mutex<[Frame]>([])
        /// Every frame the adapter sent, in order.
        var received: [Frame] { seen.withLock { $0 } }

        fileprivate init(_ wire: Wire) { self.wire = wire }

        /// The next text or binary frame; `nil` when the client closed.
        func receive() async throws -> Frame? {
            let frame = try await wire.readFrame()
            if let frame { seen.withLock { $0.append(frame) } }
            return frame
        }

        /// The next text frame parsed as JSON, skipping binary ones.
        func receiveJSON() async throws -> [String: Any]? {
            while let frame = try await receive() {
                if case .text(let text) = frame {
                    return (try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any]) ?? [:]
                }
            }
            return nil
        }

        func send(_ text: String) async throws { try await wire.writeFrame(opcode: 1, Data(text.utf8)) }
        func send(json: [String: Any]) async throws {
            try await send(String(decoding: try JSONSerialization.data(withJSONObject: json), as: UTF8.self))
        }
        func close() async { try? await wire.writeFrame(opcode: 8, Data([0x03, 0xE8])) }
    }
}

/// Bytes in and out of one connection.
final class Wire: Sendable {
    private let connection: NWConnection
    private let buffer = Mutex(Data())

    init(_ connection: NWConnection) { self.connection = connection }

    private func more() async throws -> Bool {
        let data: Data? = try await withCheckedThrowingContinuation { continuation in
            connection.receive(minimumIncompleteLength: 1, maximumLength: 1 << 16) { data, _, complete, error in
                if let error { continuation.resume(throwing: error) } else if let data, !data.isEmpty {
                    continuation.resume(returning: data)
                } else {
                    continuation.resume(returning: complete ? nil : Data())
                }
            }
        }
        guard let data else { return false }
        buffer.withLock { $0.append(data) }
        return true
    }

    private func take(_ count: Int) async throws -> Data? {
        while buffer.withLock({ $0.count }) < count { guard try await more() else { return nil } }
        return buffer.withLock { buffer in
            let piece = buffer.prefix(count)
            buffer.removeFirst(count)
            return Data(piece)
        }
    }

    private func takeHead() async throws -> String? {
        let end = Data("\r\n\r\n".utf8)
        while true {
            if let range = buffer.withLock({ $0.range(of: end) }) {
                return buffer.withLock { buffer in
                    let head = String(decoding: buffer[buffer.startIndex..<range.lowerBound], as: UTF8.self)
                    buffer.removeSubrange(buffer.startIndex..<range.upperBound)
                    return head
                }
            }
            guard try await more() else { return nil }
        }
    }

    func readRequest() async throws -> FakeServer.Request? {
        guard let head = try await takeHead() else { return nil }
        let lines = head.components(separatedBy: "\r\n")
        let parts = lines[0].split(separator: " ")
        guard parts.count >= 2 else { return nil }
        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { continue }
            headers[line[..<colon].lowercased()] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        var body = Data()
        if let length = headers["content-length"].flatMap(Int.init), length > 0 {
            body = try await take(length) ?? Data()
        } else if headers["transfer-encoding"]?.lowercased() == "chunked" {
            while let line = try await readLine(), let size = Int(line, radix: 16), size > 0 {
                body += try await take(size) ?? Data()
                _ = try await take(2)
            }
            _ = try await readLine()
        }
        let components = URLComponents(string: String(parts[1]))
        return FakeServer.Request(
            method: String(parts[0]), path: components?.path ?? "", query: components?.queryItems ?? [], headers: headers,
            body: body, raw: head)
    }

    private func readLine() async throws -> String? {
        let end = Data("\r\n".utf8)
        while true {
            if let range = buffer.withLock({ $0.range(of: end) }) {
                return buffer.withLock { buffer in
                    let line = String(decoding: buffer[buffer.startIndex..<range.lowerBound], as: UTF8.self)
                    buffer.removeSubrange(buffer.startIndex..<range.upperBound)
                    return line
                }
            }
            guard try await more() else { return nil }
        }
    }

    func write(_ data: Data) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            connection.send(
                content: data,
                completion: .contentProcessed { error in
                    if let error { continuation.resume(throwing: error) } else { continuation.resume() }
                })
        }
    }

    func respond(status: Int, headers: [String: String], body: [Data], pause: Duration) async throws {
        var head = "HTTP/1.1 \(status) \(status < 300 ? "OK" : "Error")\r\n"
        for (name, value) in headers { head += "\(name): \(value)\r\n" }
        if body.count == 1 {
            head += "Content-Length: \(body[0].count)\r\n\r\n"
            try await write(Data(head.utf8) + body[0])
            return
        }
        head += "Transfer-Encoding: chunked\r\n\r\n"
        try await write(Data(head.utf8))
        for (index, piece) in body.enumerated() {
            if index > 0, pause > .zero { try await Task.sleep(for: pause) }
            try await write(Data(String(piece.count, radix: 16).utf8) + Data("\r\n".utf8) + piece + Data("\r\n".utf8))
        }
        try await write(Data("0\r\n\r\n".utf8))
    }

    func upgrade(_ request: FakeServer.Request) async throws {
        let key = request.headers["sec-websocket-key"] ?? ""
        let accept = Data(Insecure.SHA1.hash(data: Data((key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11").utf8)))
            .base64EncodedString()
        try await write(
            Data(
                "HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: \(accept)\r\n\r\n"
                    .utf8))
    }

    /// The next whole message (continuation frames joined), answering pings. `nil` on close.
    func readFrame() async throws -> FakeServer.Socket.Frame? {
        var message = Data()
        var kind: UInt8 = 0
        while true {
            guard let header = try await take(2) else { return nil }
            let fin = header[0] & 0x80 != 0
            let opcode = header[0] & 0x0F
            var length = Int(header[1] & 0x7F)
            if length == 126, let more = try await take(2) {
                length = Int(more[0]) << 8 | Int(more[1])
            } else if length == 127, let more = try await take(8) {
                length = more.reduce(0) { $0 << 8 | Int($1) }
            }
            let mask = header[1] & 0x80 != 0 ? try await take(4) : nil
            var payload = try await take(length) ?? Data()
            if let mask { payload = Data(payload.enumerated().map { $0.element ^ mask[$0.offset % 4] }) }
            switch opcode {
            case 8: return nil
            case 9:
                try await writeFrame(opcode: 10, payload)
                continue
            case 10: continue
            case 0: message += payload
            default:
                kind = opcode
                message = payload
            }
            guard fin else { continue }
            return kind == 1 ? .text(String(decoding: message, as: UTF8.self)) : .binary(message)
        }
    }

    func writeFrame(opcode: UInt8, _ payload: Data) async throws {
        var frame = Data([0x80 | opcode])
        if payload.count < 126 {
            frame.append(UInt8(payload.count))
        } else if payload.count < 65536 {
            frame.append(126)
            frame.append(contentsOf: [UInt8(payload.count >> 8), UInt8(payload.count & 0xFF)])
        } else {
            frame.append(127)
            frame.append(contentsOf: (0..<8).reversed().map { UInt8((payload.count >> ($0 * 8)) & 0xFF) })
        }
        try await write(frame + payload)
    }
}
