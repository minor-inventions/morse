// Serves the suite's made-up apps (evals/do/pages) on this Mac's loopback address and keeps what
// each page reports, so a run is graded on what really changed in the app. Nothing else can reach it.
import Foundation
import Network

final class PageServer {
    /// One page of one run: what it held when it opened, what it holds now, and what happened in it.
    struct Report {
        var start: [String: Any]
        var end: [String: Any]
        var log: [String]
        var sent: Int
        var visible: Bool?
    }

    let folder: URL
    private let listener: NWListener
    private let queue = DispatchQueue(label: "live-do.pages")
    /// By the page's `run`. Read and written on `queue`.
    private var reports: [String: Report] = [:]

    /// Nil when no port could be opened.
    init?(_ folder: URL) {
        self.folder = folder
        let settings = NWParameters.tcp
        settings.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        guard let listener = try? NWListener(using: settings) else { return nil }
        self.listener = listener
        let ready = DispatchSemaphore(value: 0)
        listener.stateUpdateHandler = { if case .ready = $0 { ready.signal() } }
        listener.newConnectionHandler = { [weak self] connection in
            guard let self else { return }
            connection.start(queue: self.queue)
            self.read(connection, so: Data())
        }
        listener.start(queue: queue)
        guard ready.wait(timeout: .now() + 5) == .success else { return nil }
    }

    /// The page's address. `turn` starts its lists from another place.
    func address(_ page: String, run: String, turn: Int) -> String {
        let name = URL(fileURLWithPath: page).lastPathComponent
        return "http://127.0.0.1:\(listener.port?.rawValue ?? 0)/\(name)?run=\(run)&v=\(turn)"
    }

    func report(_ run: String) -> Report? { queue.sync { reports[run] } }

    private func read(_ connection: NWConnection, so far: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) { [weak self] data, _, ended, error in
            guard let self, error == nil else { return connection.cancel() }
            let all = far + (data ?? Data())
            guard let head = all.range(of: Data("\r\n\r\n".utf8)) else {
                return ended ? connection.cancel() : self.read(connection, so: all)
            }
            let lines = String(decoding: all[..<head.lowerBound], as: UTF8.self).components(separatedBy: "\r\n")
            let length =
                lines.first { $0.lowercased().hasPrefix("content-length:") }
                .flatMap { Int($0.dropFirst(15).trimmingCharacters(in: .whitespaces)) } ?? 0
            let body = all[head.upperBound...]
            guard body.count >= length || ended else { return self.read(connection, so: all) }
            let parts = lines[0].split(separator: " ")
            guard parts.count > 1, let url = URLComponents(string: String(parts[1])) else { return connection.cancel() }
            self.answer(connection, url, posted: parts[0] == "POST" ? Data(body) : nil)
        }
    }

    private func answer(_ connection: NWConnection, _ url: URLComponents, posted: Data?) {
        var content = Data()
        var status = "200 OK"
        if let posted {
            if let run = url.queryItems?.first(where: { $0.name == "run" })?.value { keep(posted, run: run) }
        } else {
            // A file of the pages' own folder, by name alone.
            let file = folder.appendingPathComponent((url.path as NSString).lastPathComponent)
            if let found = try? Data(contentsOf: file) { content = found } else { status = "404 Not Found" }
        }
        let types = ["html": "text/html; charset=utf-8", "js": "text/javascript", "css": "text/css"]
        let type = types[(url.path as NSString).pathExtension] ?? "text/plain"
        let head =
            "HTTP/1.1 \(status)\r\nContent-Type: \(type)\r\nContent-Length: \(content.count)\r\n"
            + "Cache-Control: no-store\r\nConnection: close\r\n\r\n"
        let finish = {
            connection.send(content: content, completion: .contentProcessed { _ in connection.cancel() })
        }
        // `delay=MS` (at most 5000): a slow server that answers at once and sends the page MS later, so a
        // page task has a real page load to wait for.
        let delay = min(url.queryItems?.first { $0.name == "delay" }?.value.flatMap { Int($0) } ?? 0, 5000)
        connection.send(content: Data(head.utf8), completion: .contentProcessed { _ in })
        guard posted == nil, delay > 0 else { return finish() }
        queue.asyncAfter(deadline: .now() + .milliseconds(delay), execute: finish)
    }

    private func keep(_ posted: Data, run: String) {
        guard let said = try? JSONSerialization.jsonObject(with: posted) as? [String: Any] else { return }
        let state = said.filter { ["data", "ui"].contains($0.key) }
        let sent = said["sent"] as? Int ?? 0
        var report = reports[run] ?? Report(start: state, end: state, log: [], sent: 0)
        // Two reports can arrive out of order; the first is what the page started from, however late.
        if sent == 1 { report.start = state }
        guard sent > report.sent else { return reports[run] = report }
        report.end = state
        report.log = said["log"] as? [String] ?? []
        report.visible = said["visible"] as? Bool
        report.sent = sent
        reports[run] = report
    }
}
