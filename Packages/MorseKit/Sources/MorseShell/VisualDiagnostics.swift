import Foundation
import MorseCore
import MorseModels
import MorseVisuals

/// No message, attributes dictionary, prompt, source or error description is accepted.
@MainActor public final class VisualDiagnostics {
    public enum Outcome: String, Codable, Sendable {
        case playback, interrupted, running, passedThrough, clarification, committed, recovered, degraded, failed,
            stopped
    }
    public enum Stage: String, Codable, Sendable {
        case routing, privacy, graph, scene, spatial, generation, validation, renderer, selection, refinement, delivery
    }
    public enum Code: String, Codable, Sendable {
        case unchanged, ready, displayFailed, start, retry, preview, firstText, generated, accepted, rejected, blocked,
            stale, repair, switchedFormat
        case invalid, incomplete, limit, amounts, unavailable, unknown, cancelled, alternate, primary, replaced
        case notSetUp, badKey, badModel, busy, offline, unreachable, timeout, refused, cutOff, server
        public static func failure(_ error: Error) -> Self {
            if let issue = error as? AssistantError {
                switch issue {
                case .notSetUp: return .notSetUp
                case .badKey: return .badKey
                case .badModel: return .badModel
                case .busy: return .busy
                case .offline: return .offline
                case .unreachable: return .unreachable
                case .timeout: return .timeout
                case .refused: return .refused
                case .cutOff: return .cutOff
                case .server: return .server
                }
            }
            if error is CancellationError { return .cancelled }
            if let issue = error as? VisualError {
                switch issue {
                case .invalid: return .invalid
                case .incomplete: return .incomplete
                case .limit: return .limit
                }
            }
            return .unknown
        }
    }
    public struct Event: Codable, Sendable {
        public let ms: Int
        public let stage: Stage
        public let code: Code
        public let attempt: Int?
        public let bytes: Int?
        public let quality: SpatialQuality?
    }
    public struct Record: Codable, Sendable {
        public let id: UUID
        public let started: Date
        public let chat: Bool
        public let route: VisualRoute
        public let provider, model: String
        public var outcome: Outcome = .running
        public var durationMS: Int?
        public var kind: Scene.Kind?
        public var events = [Event]()
    }

    /// The recorder owns only values. Clearing or evicting a record invalidates all late callbacks.
    @MainActor public final class Trace {
        private weak var owner: VisualDiagnostics?
        private let start = ContinuousClock.now
        private let id: UUID
        private let token: UUID?
        fileprivate init(_ owner: VisualDiagnostics, _ id: UUID) {
            token = owner.capture.session
            self.owner = owner
            self.id = id
        }
        public func capture(_ flow: Flow) {
            guard let buffer = owner?.capture, buffer.accepts(token) else { return }
            if let scene = flow.scene, let source = scene.program, let control = scene.control {
                guard
                    let text = VisualCapture.program(
                        source, title: flow.title, summary: flow.summary,
                        control: control, stages: scene.narration, extras: scene.extraControls,
                        simulation: scene.simulation)
                else { return }
                buffer.append(id: id, attempt: nil, flow: nil, program: text)
            } else {
                buffer.append(id: id, attempt: nil, flow: flow, program: nil)
            }
        }
        public func capture(_ proposal: SpatialProgram, attempt: Int) {
            guard let buffer = owner?.capture, buffer.accepts(token),
                let text = VisualCapture.program(
                    proposal.source, title: proposal.title, summary: proposal.summary,
                    control: proposal.control, stages: proposal.stages, extras: proposal.extras,
                    simulation: proposal.simulation)
            else { return }
            buffer.append(id: id, attempt: attempt, flow: nil, program: text)
        }
        private var ms: Int { Int((start.duration(to: .now) / .milliseconds(1)).rounded()) }
        public func event(
            _ stage: Stage, _ code: Code, attempt: Int? = nil, bytes: Int? = nil, quality: SpatialQuality? = nil
        ) {
            guard let owner, let i = owner.records.firstIndex(where: { $0.id == id }),
                owner.records[i].events.count < 80
            else { return }
            owner.records[i].events.append(
                Event(ms: ms, stage: stage, code: code, attempt: attempt, bytes: bytes, quality: quality))
            if owner.records[i].outcome != .running { owner.save() }
        }
        public func displayFailed() {
            guard let owner, let i = owner.records.firstIndex(where: { $0.id == id }),
                [.committed, .recovered, .degraded].contains(owner.records[i].outcome)
            else { return }
            guard !owner.records[i].events.contains(where: { $0.code == .displayFailed }) else { return }
            owner.records[i].outcome = .degraded
            event(.renderer, .displayFailed)
        }
        public func finish(_ outcome: Outcome, kind: Scene.Kind? = nil) {
            guard let owner, let i = owner.records.firstIndex(where: { $0.id == id }),
                owner.records[i].outcome == .running
            else { return }
            let events = owner.records[i].events
            var result = outcome
            if outcome == .committed {
                if events.contains(where: { $0.code == .switchedFormat }) {
                    result = .degraded
                } else if events.contains(where: { $0.code == .retry })
                    || events.first(where: { $0.stage == .renderer && $0.code == .accepted })?.attempt.map({
                        $0 % 2 == 1
                    }) == true
                {
                    result = .recovered
                }
            }
            owner.records[i].outcome = result
            owner.records[i].durationMS = ms
            owner.records[i].kind = kind
            owner.save()
        }
    }

    public let capture = VisualCapture()
    public private(set) var records = [Record]()
    private let file: URL?
    private let io = DispatchQueue(label: "Morse.diagnostics", qos: .utility)
    private var persist: Bool
    private static let providers = Set(CleanupProvider.all.map(\.name) + ["ChatGPT", "Claude Code", "other"])
    private static let models = Set(CleanupProvider.all.flatMap(\.models).map(\.id) + ["other"])
    private struct Archive: Codable, Sendable {
        let schema: Int
        let records: [Record]
    }
    public init(file: URL? = nil, persist: Bool = false) {
        self.file = file
        self.persist = persist
        guard let file else { return }
        guard persist else { clear(); return }
        guard let size = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize, size < 2_000_000,
            let data = try? Data(contentsOf: file), let saved = try? JSONDecoder().decode(Archive.self, from: data),
            saved.schema == 1
        else { return }
        records = saved.records.suffix(100).filter {
            Self.providers.contains($0.provider) && Self.models.contains($0.model) && $0.events.count <= 80
        }
        for i in records.indices where records[i].outcome == .running { records[i].outcome = .interrupted }
    }

    public func begin(route: VisualRoute, chat: Bool, provider: String, model: String) -> Trace {
        let id = UUID()
        if records.count >= 100 { records.removeFirst() }
        records.append(
            Record(
                id: id, started: .now, chat: chat, route: route,
                provider: Self.providers.contains(provider) ? provider : "other",
                model: Self.models.contains(model) ? model : "other"))
        let trace = Trace(self, id)
        trace.event(.routing, .start)
        save()
        return trace
    }

    public func clear(persist enabled: Bool? = nil) {
        if let enabled { persist = enabled }
        capture.clear()
        records.removeAll()
        if let file {
            io.sync {
                do { try PrivateFile.remove(file) } catch {
                    Log.make("diagnostics").error("Unable to clear visual diagnostics")
                }
            }
        }
    }

    private func save() {
        guard persist, let file else { return }
        let snapshot = Archive(schema: 1, records: records)
        io.async {
            do { try PrivateFile.write(JSONEncoder().encode(snapshot), to: file) } catch {
                Log.make("diagnostics").error("Unable to save visual diagnostics")
            }
        }
    }

    public func flush() { io.sync {} }

    public func report() throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(Archive(schema: 1, records: records))
    }
}
