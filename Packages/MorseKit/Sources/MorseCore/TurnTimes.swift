import Foundation

/// One assistant turn as kept on this Mac (`TurnLog`): when, the wait, each stage in
/// milliseconds after the last speech, how the turn ended, and which brain and voice
/// answered. Names and numbers only, never what was said or shown (ADR 0006, 0035).
public struct TurnRecord: Codable, Equatable, Sendable {
    public var date: Date
    /// Last speech → first audio, or nil when no answer was heard.
    public var wait: Int?
    /// `TurnTimeline.Stage` names → milliseconds after the last speech.
    public var stages: [String: Int]
    public var ending: TurnTimeline.Ending?
    /// The answer came from a question sent before the end (ADR 0035).
    public var early: Bool
    /// Questions sent early and then cancelled in this turn.
    public var dropped: Int
    /// The brain's model id and the voice's name.
    public var brain: String
    public var voice: String

    public init(
        date: Date, wait: Int?, stages: [String: Int], ending: TurnTimeline.Ending?, early: Bool, dropped: Int,
        brain: String, voice: String
    ) {
        self.date = date
        self.wait = wait
        self.stages = stages
        self.ending = ending
        self.early = early
        self.dropped = dropped
        self.brain = brain
        self.voice = voice
    }

    func stage(_ stage: TurnTimeline.Stage) -> Int? { stages[stage.rawValue] }
}

/// The newest assistant turns' timings, one JSON line each, in
/// `~/Library/Application Support/Morse/turns.jsonl`: readable by this user only, never
/// sent anywhere, kept only while history is (ADR 0046). Kept because macOS drops info-level log lines, so the turns Savi takes
/// in a day were gone by the time anyone looked. `just turn-times` reads it.
public struct TurnLog: Sendable {
    public let url: URL
    /// How many turns to keep: weeks of questions, a few hundred kilobytes.
    public let keep: Int

    public init(url: URL, keep: Int = 1000) {
        self.url = url
        self.keep = keep
    }

    /// `~/Library/Application Support/Morse/turns.jsonl`.
    public static let standard = TurnLog(
        url: URL.applicationSupportDirectory.appendingPathComponent("Morse/turns.jsonl"))

    static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = .sortedKeys
        return encoder
    }()

    static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()

    /// Every turn kept, oldest first. A missing file is none; a damaged line is skipped.
    public func load() -> [TurnRecord] {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return text.split(separator: "\n").compactMap { try? Self.decoder.decode(TurnRecord.self, from: Data($0.utf8)) }
    }

    /// One write at a time, across every `TurnLog`: two turns ending together both stay.
    private static let writes = DispatchQueue(label: "fyi.savi.morse.turns")

    /// Adds `record` at the end, dropping the oldest past `keep`. The file is owner-only
    /// from the moment it exists, and replaced in one step.
    public func add(_ record: TurnRecord) throws {
        try Self.writes.sync { try write(record) }
    }

    /// Deletes the file, with history's "Clear History" or its switch turned off.
    public func clear() throws {
        try Self.writes.sync {
            guard FileManager.default.fileExists(atPath: url.path) else { return }
            try FileManager.default.removeItem(at: url)
        }
    }

    private func write(_ record: TurnRecord) throws {
        let files = FileManager.default
        let folder = url.deletingLastPathComponent()
        if !files.fileExists(atPath: folder.path) {
            try files.createDirectory(
                at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        }
        let records = (load() + [record]).suffix(keep)
        var data = Data()
        for record in records {
            data += try Self.encoder.encode(record)
            data += Data("\n".utf8)
        }
        let temporary = folder.appendingPathComponent(".turns-\(UUID().uuidString).jsonl")
        // open(2) with the mode, so the file is never readable by others.
        let descriptor = open(temporary.path, O_WRONLY | O_CREAT | O_EXCL, 0o600)
        guard descriptor >= 0 else { throw CocoaError(.fileWriteUnknown) }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        do {
            try handle.write(contentsOf: data)
            try handle.close()
            _ = try files.replaceItemAt(url, withItemAt: temporary)
        } catch {
            try? files.removeItem(at: temporary)
            throw error
        }
    }
}

/// Where the wait went over a set of turns: each step from the last word to the first
/// sound, median and slowest 10%, and how the turns ended. `just turn-times`.
public struct TurnTimes: Sendable {
    /// Median and p90 (nearest rank, as `just eval` counts) of some milliseconds.
    public struct Spread: Sendable, Equatable {
        public var count: Int
        public var median: Int
        public var p90: Int

        init(_ values: [Int]) {
            let sorted = values.sorted()
            count = sorted.count
            func rank(_ fraction: Double) -> Int {
                guard !sorted.isEmpty else { return 0 }
                let rank = Int((fraction * Double(sorted.count)).rounded(.up))
                return sorted[min(max(rank, 1), sorted.count) - 1]
            }
            median = rank(0.5)
            p90 = rank(0.9)
        }
    }

    public struct Step: Sendable {
        public var name: String
        public var spread: Spread
        public var median: Int { spread.median }
        public var p90: Int { spread.p90 }
    }

    public struct EndingCount: Sendable {
        public var ending: TurnTimeline.Ending?
        public var wait: Spread
    }

    public static let waitingForEnd = "Waiting to be sure you'd finished"
    public static let sending = "Getting the question out (from the end)"
    public static let brain = "The brain's first words"
    public static let firstPiece = "Until a piece to speak (includes any wait to use an early reply)"
    public static let voice = "The voice's first sound"

    /// The steps, in order; for each turn they add up to its wait.
    static let path: [(String, TurnTimeline.Stage, TurnTimeline.Stage)] = [
        (waitingForEnd, .lastSpeech, .endDecided),
        (sending, .endDecided, .requestSent),
        (brain, .requestSent, .firstToken),
        (firstPiece, .firstToken, .firstSentence),
        (voice, .firstSentence, .firstAudio),
    ]

    public let steps: [Step]
    public let wait: Spread
    public let endings: [EndingCount]
    /// Turns answered from a question sent early, and early questions cancelled.
    public let early: Int
    public let dropped: Int
    /// Turns with no answer heard (an error, or stopped before it spoke).
    public let unanswered: Int
    public let count: Int

    public init(_ turns: [TurnRecord]) {
        let answered = turns.filter { $0.wait != nil }
        count = turns.count
        unanswered = turns.count - answered.count
        wait = Spread(answered.compactMap(\.wait))
        steps = Self.path.map { name, from, to in
            Step(
                name: name,
                spread: Spread(
                    answered.compactMap { turn in turn.stage(to).flatMap { end in turn.stage(from).map { end - $0 } } })
            )
        }
        let kinds: [TurnTimeline.Ending?] = TurnTimeline.Ending.allCases + [nil]
        endings = kinds.compactMap { kind in
            let these = answered.filter { $0.ending == kind }
            return these.isEmpty ? nil : EndingCount(ending: kind, wait: Spread(these.compactMap(\.wait)))
        }
        early = turns.filter(\.early).count
        dropped = turns.map(\.dropped).reduce(0, +)
    }

    /// Plain text for the terminal: the steps, the wait, how turns ended.
    public var table: String {
        guard wait.count > 0 else { return "No answered turns yet. Ask the assistant a few questions first." }
        let width = (steps.map(\.name) + ["Wait (last word → first sound)"]).map(\.count).max() ?? 0
        func row(_ name: String, _ spread: Spread) -> String {
            name.padding(toLength: width, withPad: " ", startingAt: 0)
                + String(format: "  %7d ms  %7d ms", spread.median, spread.p90)
        }
        var lines = [
            "\(count) turns, \(wait.count) answered" + (unanswered > 0 ? ", \(unanswered) with no answer" : ""),
            "",
            "Step".padding(toLength: width, withPad: " ", startingAt: 0) + "     median    slowest 10%",
        ]
        lines += steps.map { row($0.name, $0.spread) }
        lines.append(row("Wait (last word → first sound)", wait))
        lines += ["", "How turns ended          turns   median wait"]
        lines += endings.map { ending in
            (ending.ending?.rawValue ?? "unknown").padding(toLength: 24, withPad: " ", startingAt: 0)
                + String(format: " %5d   %7d ms", ending.wait.count, ending.wait.median)
        }
        lines.append("")
        lines.append("Sent early: \(early) answered that way, \(dropped) cancelled before use (you talked on).")
        return lines.joined(separator: "\n")
    }
}
