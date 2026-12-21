import Foundation
import MorseVisuals
import Observation

/// Session-only. Ordinary diagnostics and chat archives never encode this buffer.
@MainActor @Observable public final class VisualCapture {
    public struct Item: Codable, Sendable {
        public let id: UUID
        public let attempt: Int?
        public let flow: Flow?
        public let program: String?
    }
    private struct Archive: Encodable {
        let replaySchema = 1
        let items: [Item]
    }
    public private(set) var session: UUID?
    public private(set) var items = [Item]()
    @ObservationIgnored private var deadline = ContinuousClock.now
    @ObservationIgnored private var timer: Task<Void, Never>?

    public init() {}

    public func start(now: ContinuousClock.Instant = .now) {
        clear()
        session = UUID()
        deadline = now.advanced(by: .seconds(600))
        timer = Task { [weak self, deadline] in
            do { try await ContinuousClock().sleep(until: deadline) } catch { return }
            self?.clear()
        }
    }

    public func clear() {
        timer?.cancel()
        timer = nil
        items.removeAll()
        session = nil
    }

    func accepts(_ token: UUID?, now: ContinuousClock.Instant = .now) -> Bool {
        guard session != nil, token == session else { return false }
        if now >= deadline { clear(); return false }
        return true
    }

    func append(id: UUID, attempt: Int?, flow: Flow?, program: String?) {
        items.removeAll { $0.id == id && $0.attempt == attempt }
        if items.count >= 20 { items.removeFirst() }
        items.append(Item(id: id, attempt: attempt, flow: flow, program: program))
    }

    public func data(now: ContinuousClock.Instant = .now) throws -> Data {
        guard accepts(session, now: now), !items.isEmpty else { throw VisualError.invalid }
        let bytes = try JSONEncoder().encode(Archive(items: items))
        guard bytes.count <= 8_000_000 else { throw VisualError.limit }
        return bytes
    }

    public func save(to url: URL) throws { try PrivateFile.write(data(), to: url) }

    static func program(
        _ source: String, title: String, summary: String, control: String, stages: [String],
        extras: [String], simulation: Simulation?
    ) -> String? {
        var header: [String: Any] = [
            "title": title, "summary": summary, "control": control, "stages": stages, "extras": extras,
        ]
        if let simulation {
            var fields = ["output": simulation.output, "rule": simulation.rule]
            fields["failure"] = simulation.failure
            header["simulation"] = fields
        }
        guard
            let bytes = try? JSONSerialization.data(
                withJSONObject: header, options: [.withoutEscapingSlashes, .sortedKeys])
        else { return nil }
        return "// " + String(decoding: bytes, as: UTF8.self) + "\n" + source
    }
}
