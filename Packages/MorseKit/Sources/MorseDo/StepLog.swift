import Foundation
import MorseCore
import Synchronization

/// One timed step of an agent run, as kept on this Mac: names and milliseconds only. Never
/// the task, a command's text or coordinates, or anything read off the screen.
public struct StepTiming: Codable, Sendable, Equatable {
    /// Every step of one run shares it.
    public var run: UUID
    public var date: Date
    public var provider: String
    public var model: String
    public var live: Bool
    public var turn: Int
    public var step: Step
    /// The command's first word (`click`, `open`), for `command` and `refused`.
    public var verb: String?
    /// Milliseconds after the run started, or after the key went up when the run knows when
    /// that was (`transcribed`).
    public var at: Int
    /// How long the step itself took, in milliseconds, when it isn't a moment.
    public var took: Int?
    /// For `tokens`: the planner request's size, how much of it the provider read from its
    /// prompt cache, what the model wrote and how much of that was thinking. Counts only.
    public var prompt: Int?
    public var cached: Int?
    public var output: Int?
    public var thinking: Int?

    public enum Step: String, Codable, Sendable {
        /// The key went up and the take was transcribed: the run starts. Only when the run
        /// knows when the key went up, and then every `at` counts from the key's release.
        case transcribed
        /// Waiting for the screen to settle after steps, before the next look; `took` is the wait.
        case settle
        /// Waiting, after the settle, for a page the steps started loading; `took` is the wait.
        case load
        /// Frame and controls read.
        case observe
        /// The planner request sent.
        case request
        /// The planner's first text arrived.
        case firstToken = "first_token"
        /// The reply's first whole line, ready to run.
        case firstLine = "first_line"
        /// The provider's token counts for the request, when it sent them.
        case tokens
        /// The safety gate's check of a step, decision model included; `took` is the check.
        case gate
        /// A countdown the step waited on; `took` is the wait.
        case countdown
        /// A command ran (or, in a dry run, was described); `took` is the command alone,
        /// without its gate and countdown.
        case command
        /// A command couldn't run against what was seen.
        case refused
        /// A line that isn't a command.
        case unreadable
        /// The planner's reply ended.
        case reply
        /// The run ended, however it did: done, stopped, failed or out of turns.
        case ended
    }

    public init(
        run: UUID, date: Date, provider: String, model: String, live: Bool, turn: Int, step: Step,
        verb: String? = nil, at: Int, took: Int? = nil, prompt: Int? = nil, cached: Int? = nil,
        output: Int? = nil, thinking: Int? = nil
    ) {
        self.run = run
        self.date = date
        self.provider = provider
        self.model = model
        self.live = live
        self.turn = turn
        self.step = step
        self.verb = verb
        self.at = at
        self.took = took
        self.prompt = prompt
        self.cached = cached
        self.output = output
        self.thinking = thinking
    }
}

/// Agent step timings, one JSON line each, appended to a file only this user can read.
public struct StepLog: Sendable {
    public let url: URL
    /// Morse's own file: moved to `.old` past `largest` and kept owner-only. A file someone names is
    /// only ever appended to, so it can't lose what was there before.
    let owned: Bool

    /// Appends to `url`, creating it owner-only if it isn't there.
    public init(url: URL) { self.init(url: url, owned: false) }

    init(url: URL, owned: Bool) {
        self.url = url
        self.owned = owned
    }

    /// `agent-steps.jsonl` in this app's own folder: `~/Library/Application Support/Morse`, or
    /// `…/Morse Dev` for a build made on this Mac (`AppIdentity`).
    public static let standard = StepLog(
        url: AppIdentity.current.folder.appendingPathComponent("agent-steps.jsonl"), owned: true)

    static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = .sortedKeys
        return encoder
    }()

    /// Past this many bytes Morse's own file becomes `agent-steps.jsonl.old` (replacing the
    /// one before) and a new one starts.
    public static let largest = 1 << 20

    public func add(_ timing: StepTiming) throws {
        var line = try Self.encoder.encode(timing)
        line.append(UInt8(ascii: "\n"))
        let folder = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(
            at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        if owned, let size = try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int,
            size > Self.largest
        {
            // One rename: no copy to half-write, and another run doing the same at once can
            // only move a newer file aside.
            // An older build may have left it readable: the steps it moves aside are locked too.
            if rename(url.path, url.path + ".old") == 0 { _ = chmod(url.path + ".old", 0o600) }
        }
        // Owner-only from creation: open(2) with the mode, never a file made first and locked
        // after. Morse's own file, if an older build left it readable, is locked too.
        let descriptor = open(url.path, O_WRONLY | O_CREAT | O_APPEND, 0o600)
        guard descriptor >= 0 else { throw CocoaError(.fileWriteNoPermission) }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        if owned { guard fchmod(descriptor, 0o600) == 0 else { throw CocoaError(.fileWriteNoPermission) } }
        try handle.write(contentsOf: line)
        try handle.close()
    }

    /// Every step kept, oldest first; a damaged line is skipped.
    public func load() -> [StepTiming] {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return text.split(separator: "\n").compactMap { try? decoder.decode(StepTiming.self, from: Data($0.utf8)) }
    }
}

/// How long the safety gate held the step that's running, for the run's timings: the run sets
/// one for each step, and `GatedExecutor` fills it in.
public final class GateClock: Sendable {
    @TaskLocal public static var current: GateClock?

    private let measured = Mutex<(check: Duration?, countdown: Duration?)>((nil, nil))

    public init() {}

    /// The check (rules and decision model) and the countdown, when there were those.
    public var times: (check: Duration?, countdown: Duration?) { measured.withLock { $0 } }
    /// Both together: what the step spent waiting on the gate.
    public var held: Duration {
        let (check, countdown) = times
        return (check ?? .zero) + (countdown ?? .zero)
    }

    func checked(_ took: Duration) { measured.withLock { $0.check = took } }
    func waited(_ took: Duration) { measured.withLock { $0.countdown = took } }
}

extension AgentSession {
    /// An error's type and case, without what it carries (an app's name, a message).
    static func kind(_ error: any Error) -> String {
        if let error = error as? AgentError { return "AgentError." + error.name }
        if let error = error as? URLError { return "URLError \(error.code.rawValue)" }
        let type = String(describing: Swift.type(of: error))
        let mirror = Mirror(reflecting: error)
        guard mirror.displayStyle == .enum else { return type }
        // A case with a payload names itself here; one without does through its description
        // when that's one word (its name), never a sentence written for people.
        if let label = mirror.children.first?.label { return type + "." + label }
        let name = String(describing: error)
        return name.count <= 40 && name.allSatisfy(\.isLetter) ? type + "." + name : type
    }
}
