import Foundation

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
    /// Milliseconds after the run started.
    public var at: Int
    /// How long the step itself took, in milliseconds, when it isn't a moment.
    public var took: Int?

    public enum Step: String, Codable, Sendable {
        /// Frame and controls read.
        case observe
        /// The planner request sent.
        case request
        /// The planner's first text arrived.
        case firstToken = "first_token"
        /// A command ran (or, in a dry run, was described).
        case command
        /// A command couldn't run against what was seen.
        case refused
        /// A line that isn't a command.
        case unreadable
        /// The planner's reply ended.
        case reply
    }

    public init(
        run: UUID, date: Date, provider: String, model: String, live: Bool, turn: Int, step: Step,
        verb: String? = nil, at: Int, took: Int? = nil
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
    }
}

/// Agent step timings, one JSON line each, appended to a file only this user can read.
public struct StepLog: Sendable {
    public let url: URL
    /// Morse's own file: trimmed past `largest` and kept owner-only. A file someone names is
    /// only ever appended to, so it can't lose what was there before.
    let owned: Bool

    /// Appends to `url`, creating it owner-only if it isn't there.
    public init(url: URL) { self.init(url: url, owned: false) }

    init(url: URL, owned: Bool) {
        self.url = url
        self.owned = owned
    }

    /// `~/Library/Application Support/Morse/agent-steps.jsonl`.
    public static let standard = StepLog(
        url: URL.applicationSupportDirectory.appendingPathComponent("Morse/agent-steps.jsonl"), owned: true)

    static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = .sortedKeys
        return encoder
    }()

    /// Past this many bytes Morse's own file drops its older half.
    public static let largest = 1 << 20

    public func add(_ timing: StepTiming) throws {
        var line = try Self.encoder.encode(timing)
        line.append(UInt8(ascii: "\n"))
        let folder = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(
            at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        if owned, let size = try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int,
            size > Self.largest, let kept = try? Data(contentsOf: url)
        {
            let tail = kept.suffix(Self.largest / 2)
            let start = tail.firstIndex(of: UInt8(ascii: "\n")).map { $0 + 1 } ?? tail.endIndex
            // Written beside it and swapped in whole, so a failed write never loses the old steps.
            let trimmed = url.appendingPathExtension("trimmed")
            try Self.write(kept[start...], to: trimmed, flags: O_TRUNC, lock: true)
            guard rename(trimmed.path, url.path) == 0 else { throw CocoaError(.fileWriteUnknown) }
        }
        try Self.write(line, to: url, flags: O_APPEND, lock: owned)
    }

    /// Owner-only from creation: open(2) with the mode, never a file made first and locked
    /// after. `lock`: an existing file is made owner-only too.
    private static func write(_ data: Data, to url: URL, flags: Int32, lock: Bool) throws {
        let descriptor = open(url.path, O_WRONLY | O_CREAT | flags, 0o600)
        guard descriptor >= 0 else { throw CocoaError(.fileWriteNoPermission) }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        if lock { guard fchmod(descriptor, 0o600) == 0 else { throw CocoaError(.fileWriteNoPermission) } }
        try handle.write(contentsOf: data)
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
