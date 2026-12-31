import Foundation
import MorseCore
import MorseModels
import MorseSpeech

/// No message, attributes dictionary, prompt, source or error description is accepted.
@MainActor public final class Diagnostics {
    public enum Feature: String, Codable, Sendable {
        case onboarding, visual, dictation, assistant, permissions, speechModel, download, practice
    }
    public enum Outcome: String, Codable, Sendable {
        case playback, interrupted, running, passedThrough, clarification, committed, recovered, degraded, failed,
            stopped
    }
    public enum Stage: String, Codable, Sendable {
        case audio, transcribe, cleanup, paste, context, microphone, accessibility, postEvents, screen, installation
        case planner, control, modelLoad, download, setup
        case routing, privacy, graph, scene, spatial, generation, validation, renderer, selection, refinement, delivery
    }
    public enum Code: String, Codable, Sendable {
        case silence, digitalSilence, noWords, nearFullScale, zeroGap, copied, copyFailed, discarded, interrupted
        case denied, notAsked, requested, granted, translocated, signed, adHoc, unverified, mismatch, step, confirm
        case permissionMissing, appChanged, appUnknown, copyForLater
        case resumed, waiting, practice, measured, inputUnconfirmed, noProgress, failed, completed, backup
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
            return .unknown
        }
    }
    public struct Event: Codable, Sendable {
        public let ms: Int
        public var spanMS: Int?
        public let stage: Stage
        public let code: Code
        public let attempt: Int?
        public let bytes: Int?
    }
    public struct Record: Codable, Sendable {
        public let id: UUID
        public let started: Date
        public var feature: Feature?
        public var build: String?
        public let provider, model: String
        public var outcome: Outcome = .running
        public var durationMS: Int?
        public var events = [Event]()
    }

    /// The recorder owns only values. Clearing or evicting a record invalidates all late callbacks.
    @MainActor public final class Trace {
        private weak var owner: Diagnostics?
        private let start = ContinuousClock.now
        private let id: UUID
        fileprivate init(_ owner: Diagnostics, _ id: UUID) {
            self.owner = owner
            self.id = id
        }
        private var ms: Int { Int((start.duration(to: .now) / .milliseconds(1)).rounded()) }
        public func event(
            _ stage: Stage, _ code: Code, attempt: Int? = nil, bytes: Int? = nil,
            elapsed: Int? = nil, spanMS: Int? = nil
        ) {
            guard let owner, let i = owner.records.firstIndex(where: { $0.id == id }),
                owner.records[i].events.count < 80
            else { return }
            owner.records[i].events.append(
                Event(
                    ms: elapsed ?? ms, spanMS: spanMS, stage: stage, code: code, attempt: attempt, bytes: bytes))
            if owner.records[i].outcome != .running { owner.save() }
        }
        public func finish(_ outcome: Outcome, durationMS: Int? = nil) {
            guard let owner, let i = owner.records.firstIndex(where: { $0.id == id }),
                owner.records[i].outcome == .running
            else { return }
            owner.records[i].outcome = outcome
            owner.records[i].durationMS = durationMS ?? ms
            owner.save()
        }
    }

    private static func safeBuild(_ value: String?) -> String? {
        guard let value, !value.isEmpty, value.count <= 32,
            value.utf8.allSatisfy({ $0 == 46 || (48...57).contains($0) })
        else { return nil }
        return value
    }
    private static let build = safeBuild(Bundle.main.infoDictionary?["CFBundleVersion"] as? String)
    private(set) var epoch = 0
    public private(set) var records = [Record]()
    private let file: URL?
    private let io = DispatchQueue(label: "Morse.diagnostics", qos: .utility)
    private var persist: Bool
    private static let providers = Set(CleanupProvider.all.map(\.name) + ["ChatGPT", "Claude Code", "other"])
    private static let models = Set(
        CleanupProvider.all.flatMap(\.models).map(\.id) + SpeechModel.savedIDs + LocalAsset.all.map(\.name)
            // Records from before these two were removed.
            + SpeechModels.retired + ["Parakeet Clean", "Parakeet Verbatim"] + ["other"])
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
            Self.safeBuild($0.build) == $0.build && Self.providers.contains($0.provider)
                && Self.models.contains($0.model) && $0.events.count <= 80
        }
        for i in records.indices where records[i].outcome == .running { records[i].outcome = .interrupted }
    }

    public func begin(
        provider: String = "other", model: String = "other", feature: Feature, started: Date = .now, initial: Stage,
        checkpoint: Bool = true
    ) -> Trace {
        let id = UUID()
        if records.count >= 100 { records.removeFirst() }
        records.append(
            Record(
                id: id, started: started, feature: feature, build: Self.build,
                provider: Self.providers.contains(provider) ? provider : "other",
                model: Self.models.contains(model) ? model : "other"))
        let trace = Trace(self, id)
        trace.event(initial, .start, elapsed: 0)
        if checkpoint { save() }
        return trace
    }

    public func signal(_ feature: Feature, _ stage: Stage, _ code: Code, outcome: Outcome = .failed) {
        let trace = begin(feature: feature, initial: stage, checkpoint: false)
        trace.event(stage, code)
        trace.finish(outcome)
    }

    public func setupPage(_ page: Setup.Page) {
        switch page {
        case .microphone: signal(.onboarding, .microphone, .waiting, outcome: .passedThrough)
        case .accessibility: signal(.onboarding, .accessibility, .waiting, outcome: .passedThrough)
        case .practice: signal(.onboarding, .setup, .practice, outcome: .passedThrough)
        case .goodbye: signal(.onboarding, .setup, .completed, outcome: .passedThrough)
        default: break
        }
    }

    public func clear(persist enabled: Bool? = nil) {
        if let enabled { persist = enabled }
        epoch &+= 1
        records.removeAll()
        if let file {
            io.sync {
                do { try PrivateFile.remove(file) } catch {
                    Log.make("diagnostics").error("Unable to clear diagnostics")
                }
            }
        }
    }

    private func save() {
        guard persist, let file else { return }
        let snapshot = Archive(schema: 1, records: records)
        io.async {
            do { try PrivateFile.write(JSONEncoder().encode(snapshot), to: file) } catch {
                Log.make("diagnostics").error("Unable to save diagnostics")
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
