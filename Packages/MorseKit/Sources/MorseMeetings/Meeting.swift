import Foundation
import MorseModelCore

/// A meeting Morse took notes on, kept on this Mac until the user deletes it.
public struct Meeting: Codable, Equatable, Identifiable, Sendable {
    public enum Stage: String, Codable, Sendable {
        /// The recording is on disk, still to be written up. Also what a crash or a quit leaves.
        case recorded
        case done
    }

    public let id: UUID
    public var title: String
    /// `MeetingPlatform.id`, or nil when the user started it themselves.
    public let platform: String?
    public let started: Date
    public var seconds: Double = 0
    public var stage = Stage.recorded
    public var people: [Person] = []
    public var transcript: [Said] = []
    /// Notes the user said to themselves while muted in the call. Kept out of the transcript, the
    /// summary and `markdown`, which get shared.
    public var asides: [Said]?
    private var savedHighlights: [MeetingHighlight]?
    public var highlights: [MeetingHighlight] {
        get { savedHighlights ?? [] }
        set { savedHighlights = newValue.isEmpty ? nil : newValue }
    }

    public func hasVoiceNote(for highlight: UUID) -> Bool {
        timeline.notes?.contains { $0.highlight == highlight } == true
    }

    public func voiceNotes(for highlight: UUID) -> [Said] {
        guard let spans = timeline.notes?.filter({ $0.highlight == highlight }), !spans.isEmpty else { return [] }
        return (asides ?? []).filter { line in
            let middle = (line.start + line.end) / 2
            return spans.contains { $0.start <= middle && middle <= ($0.end ?? .infinity) }
        }
    }

    mutating func resolveHighlights() {
        guard var marks = savedHighlights else { return }
        let spans = transcript.flatMap {
            [HighlightSession.milliseconds($0.start), HighlightSession.milliseconds($0.end)]
        }
        for i in marks.indices { marks[i].line = HighlightSession.target(at: marks[i].time, spans: spans) }
        savedHighlights = marks
    }

    /// Markdown. Nil when no model could write them.
    public var notes: String?
    /// The model that wrote `notes`. Nil in meetings from before Morse kept it.
    public var writtenBy: String?
    /// The model the user picked couldn't write them, so this Mac did.
    public var fallback: Fallback?
    /// The user's permission, as this was recorded, to send meetings to the provider they'd picked. Nil when
    /// they hadn't, so it's never sent by itself.
    var grant: UUID?
    /// The Mac's own sound never came through: System Audio Recording is probably off.
    public var missedCall = false
    /// The recording failed before the call ended, so the end is missing.
    public var cutShort: Bool?
    var timeline = SpeakerTimeline()

    public struct Fallback: Codable, Equatable, Sendable {
        public let from: String
        /// "you were offline".
        public let why: String

        public init(from: String, why: String) { (self.from, self.why) = (from, why) }

        init(from writer: NotesWriter, _ error: any Error) { self.init(from: writer.name, why: Self.why(error)) }

        public var sentence: String { "\(from) couldn’t write these notes: \(why)." }

        /// Our own words for each kind of error, since a server's message could quote the call.
        private static func why(_ error: any Error) -> String {
            if error is CancellationError { return "it was turned off" }
            guard let error = error as? CleanupError else { return "something went wrong" }
            return switch error {
            case .offline: "you were offline"
            case .busy: "it was busy, or your account is out of credit"
            case .planLimit: "you reached your ChatGPT usage limit"
            case .planAccess: "ChatGPT needs you to sign in again"
            case .noKey: "Morse couldn’t find its key"
            case .badKey: "its key wasn’t accepted"
            case .noModel, .badModel: "that model isn’t available"
            case .noZeroRetention: "nobody offers it with zero data retention"
            case .refused: "it declined"
            case .timeout: "it took too long"
            case .badAddress, .unreachable: "Morse couldn’t reach it"
            case .unusable, .changedMeaning: "its reply couldn’t be used"
            case .localUnavailable: "it isn’t available on this Mac"
            case .server(403): "it refused the request"
            case .server(let status): "it had a problem (error \(status))"
            }
        }
    }

    init(id: UUID = UUID(), platform: MeetingPlatform?, app: String? = nil, started: Date) {
        self.id = id
        self.platform = platform?.id
        self.started = started
        title = platform.map { "\($0.name) call" } ?? app ?? "Meeting"
    }

    /// The whole meeting as one readable file.
    public var markdown: String {
        var text = "# \(title)\n\n\(started.formatted(date: .long, time: .shortened))"
        text += " · \(max(1, Int((seconds / 60).rounded()))) min"
        if !people.isEmpty { text += "\n\n" + people.map(\.name).joined(separator: ", ") }
        if cutShort == true { text += "\n\nThe recording was cut short, so the end is missing." }
        if let notes { text += "\n\n" + notes }
        text += "\n\n## Transcript\n"
        for line in transcript { text += "\n**\(line.speaker)** (\(Self.clock(line.start))): \(line.text)\n" }
        return text
    }

    public static func clock(_ seconds: Double) -> String {
        let whole = Int(seconds)
        let tail = String(format: "%02d:%02d", whole / 60 % 60, whole % 60)
        return whole >= 3600 ? "\(whole / 3600):\(tail)" : tail
    }
}

/// One meeting's folder: `meeting.json`, `notes.md` to read or copy, `meaning.bin` to find it by what was meant,
/// and the two recordings until they've been written up.
struct MeetingFolder: Sendable {
    let url: URL

    var mic: URL { url.appending(path: "mic.pcm") }
    var call: URL { url.appending(path: "call.pcm") }
    var notes: URL { url.appending(path: "notes.md") }
    private var record: URL { url.appending(path: "meeting.json") }
    private var print: URL { url.appending(path: "meaning.bin") }

    func load() -> Meeting? {
        (try? Data(contentsOf: record)).flatMap { try? JSONDecoder().decode(Meeting.self, from: $0) }
    }

    func save(_ meeting: Meeting) throws {
        // The record last: it's what loads, so if either fails the meeting is still what it was.
        if meeting.stage == .done { try write(Data(meeting.markdown.utf8), to: notes) }
        try saveRecord(meeting)
    }

    func saveRecord(_ meeting: Meeting) throws {
        try write(JSONEncoder().encode(meeting), to: record)
    }

    private func write(_ data: Data, to file: URL) throws {
        try data.write(to: file, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }

    func loadPrint() -> [UInt8]? { (try? Data(contentsOf: print)).map { [UInt8]($0) } }
    func save(print bytes: [UInt8]) throws { try write(Data(bytes), to: print) }
    var hasPrint: Bool {
        do {
            _ = try FileManager.default.attributesOfItem(atPath: print.path)
            return true
        } catch CocoaError.fileReadNoSuchFile { return false } catch { return true }
    }

    func deletePrint() throws {
        do { try FileManager.default.removeItem(at: print) } catch CocoaError.fileNoSuchFile {}
    }

    func deleteAudio() {
        for file in [mic, call] { try? FileManager.default.removeItem(at: file) }
    }
}

/// Every meeting, one folder each, readable by this user only.
public struct MeetingLibrary: Sendable {
    public let root: URL

    public init(root: URL) { self.root = root }

    func folder(_ id: UUID) -> MeetingFolder { MeetingFolder(url: root.appending(path: id.uuidString)) }

    func create(_ meeting: Meeting) throws -> MeetingFolder {
        let folder = folder(meeting.id)
        try FileManager.default.createDirectory(
            at: folder.url, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try folder.save(meeting)
        return folder
    }

    func all() -> [Meeting] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []
        return names.compactMap(UUID.init).compactMap { folder($0).load() }.sorted { $0.started > $1.started }
    }

    func delete(_ id: UUID) throws { try FileManager.default.removeItem(at: folder(id).url) }

    public func notes(_ id: UUID) -> URL { folder(id).notes }
}
