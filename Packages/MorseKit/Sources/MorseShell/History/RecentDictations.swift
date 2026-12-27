import Foundation

/// What you said, newest first, for Home, the menu bar popover and the chat. Kept in
/// `HistoryFile` on this Mac when history is on: dictations for a week, chats for `chatAge`, at
/// most 500 of each. Never logged.
public struct RecentDictations: Sendable, Equatable {
    public struct Correction: Sendable, Equatable, Codable {
        public let text: String
        public let afterSteps: Int

        public init(_ text: String, afterSteps: Int) {
            self.text = text
            self.afterSteps = afterSteps
        }
    }

    /// Only explicit non-success endings. Older entries have no outcome metadata.
    public enum Interruption: String, Codable, Sendable {
        case failed, stopped

        public init(from decoder: any Decoder) throws {
            let value = try decoder.singleValueContainer().decode(String.self)
            // A newer interruption is neither a successful reply nor safe to continue.
            self = Self(rawValue: value) ?? .failed
        }
    }

    public struct Entry: Identifiable, Sendable, Equatable, Codable {
        public let id: Int
        public let text: String
        /// The app in front when the key went down: where the text went.
        public let app: String
        /// That app's bundle ID, when macOS gave one: for its icon.
        public let bundleID: String?
        public let date: Date
        /// For a question to the assistant: what it answered, and `text` is the question.
        /// Nil for a
        /// dictation. Never what was on screen. Absent in files written before the assistant.
        public fileprivate(set) var answer: String?
        public fileprivate(set) var visual: VisualAttachment?
        /// For a request Morse carried out (Do it): each step as the pill showed it, and
        /// `answer` is Morse's reply. Nil for a dictation or a question; absent in older files.
        public fileprivate(set) var steps: [String]?
        public fileprivate(set) var interruption: Interruption?
        public let startsTask: Bool?
        public let requestRoute: RequestRoute?
        /// A question about the drawing above it, which stays the current drawing.
        public let aboutDrawing: Bool?
        /// Complete typing steps by index, under the same local history controls as their
        /// previews. Older files have only previews.
        public fileprivate(set) var fullTyping: [Int: String]?
        /// User replies sent while this request ran, in order. Absent in older files.
        public let corrections: [Correction]?

        public init(
            id: Int, text: String, app: String, bundleID: String?, date: Date, answer: String? = nil,
            steps: [String]? = nil, fullTyping: [Int: String]? = nil, corrections: [Correction] = [],
            visual: VisualAttachment? = nil, interruption: Interruption? = nil, startsTask: Bool = false,
            requestRoute: RequestRoute? = nil, aboutDrawing: Bool = false
        ) {
            self.aboutDrawing = aboutDrawing ? true : nil
            self.id = id
            self.text = text
            self.app = app
            self.bundleID = bundleID
            self.date = date
            self.answer = answer
            self.visual = visual
            self.steps = steps
            self.interruption = interruption
            self.startsTask = startsTask ? true : nil
            self.requestRoute = requestRoute
            self.corrections = corrections.isEmpty ? nil : corrections
            self.fullTyping = fullTyping?.isEmpty == false ? fullTyping : nil
        }

        /// Said to the assistant (a question, or a request it carried out), not dictated.
        public var isAssistant: Bool { answer != nil || steps != nil }

        /// Morse added the drawing to its own answer. The words are the reply, so "make it
        /// shorter" means them. A drawing the user asked for has its caption as the reply.
        public var isIllustrated: Bool { visual.map { $0.flow.summary != answer } ?? false }

        /// The text as one paragraph, for a row of one or two lines: line breaks and
        /// runs of spaces become one space.
        public var preview: String {
            text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        }
    }

    /// How long ago a dictation was, for the menu bar popover: "now", minutes, then the
    /// time of day, then the day.
    public enum Age: Equatable, Sendable {
        /// Under a minute ago (or a clock that moved back).
        case now
        case minutes(Int)
        /// An hour or more ago, earlier today.
        case today(Date)
        /// Before today.
        case earlier(Date)

        public init(of date: Date, now: Date = .now, calendar: Calendar = .current) {
            let seconds = now.timeIntervalSince(date)
            if seconds < 60 {
                self = .now
            } else if seconds < 3600 {
                self = .minutes(Int(seconds / 60))
            } else if calendar.isDate(date, inSameDayAs: now) {
                self = .today(date)
            } else {
                self = .earlier(date)
            }
        }
    }

    /// The most dictations kept, and the most chat exchanges.
    public static let limit = 500
    /// The oldest a dictation gets before it's dropped, and a chat's steps and typed text.
    public static let maxAge: TimeInterval = 7 * 24 * 3600
    /// How long the chat's requests and replies are kept. The user can choose `maxAge` instead.
    public static let chatAgeDefault: TimeInterval = 30 * 24 * 3600
    public var chatAge = chatAgeDefault { didSet { if chatAge != oldValue { prune() } } }

    public private(set) var entries: [Entry] = []
    public internal(set) var recovery: HistoryFile.Recovery?

    /// Turning retention off removes the damaged file but keeps this session in memory.
    public mutating func didDeleteFile() { recovery = nil }

    /// The normal chat while a private one is open. Still on disk, out of the private chat's reach.
    private var setAside: [Entry]?
    public var isPrivate: Bool { setAside != nil }
    /// What may be written to disk: everything but a private chat.
    public var saved: [Entry] {
        guard let setAside else { return entries }
        return (entries.filter { !$0.isAssistant } + setAside).sorted { $0.date > $1.date }
    }

    /// Starts an empty chat that is never saved, remembered or searched.
    public mutating func startPrivateChat() {
        guard !isPrivate else { return }
        setAside = entries.filter(\.isAssistant)
        entries.removeAll(where: \.isAssistant)
    }

    /// The private chat is gone for good, and the normal one is back.
    public mutating func endPrivateChat(now: Date = .now) {
        guard isPrivate else { return }
        entries = saved
        setAside = nil
        prune(now: now)
    }

    /// Wake just past the first moment anything here has to go, even on an idle Mac.
    public var nextExpiry: Date? {
        (entries + (setAside ?? [])).map { entry in
            let short = !entry.isAssistant || entry.steps?.isEmpty == false || entry.fullTyping != nil
            return entry.date.addingTimeInterval((short ? Self.maxAge : chatAge) + 1)
        }.min()
    }
    private var count = 0
    /// The live chat turn has this identity before its answer goes into history.
    public var nextID: Int { count + 1 }

    public init() {}

    /// Dictations read back from disk: sorted newest first, then pruned as of `now`.
    public init(entries: [Entry], now: Date = .now, chatAge: TimeInterval = chatAgeDefault) {
        self.chatAge = chatAge
        self.entries = entries.sorted { $0.date > $1.date }
        count = entries.map(\.id).max() ?? 0
        prune(now: now)
    }

    /// `answer`: the assistant's answer, when `text` was a question to it. `steps`: what it
    /// did, when `text` was a request it carried out.
    public mutating func add(
        _ text: String, app: String, bundleID: String? = nil, at date: Date = .now, answer: String? = nil,
        steps: [String]? = nil, fullTyping: [Int: String]? = nil, corrections: [Correction] = [],
        visual: VisualAttachment? = nil, interruption: Interruption? = nil, startsTask: Bool = false,
        requestRoute: RequestRoute? = nil, aboutDrawing: Bool = false
    ) {
        count += 1
        entries.insert(
            Entry(
                id: count, text: text, app: app, bundleID: bundleID, date: date, answer: answer, steps: steps,
                fullTyping: fullTyping, corrections: corrections, visual: visual, interruption: interruption,
                startsTask: startsTask,
                requestRoute: requestRoute, aboutDrawing: aboutDrawing), at: 0)
        prune(now: date)
    }

    public mutating func completeReply(_ original: Entry, tail: String) -> Bool {
        guard let i = entries.firstIndex(where: \.isAssistant), entries[i] == original,
            original.interruption == .stopped, original.steps?.isEmpty != false,
            original.visual == nil, let partial = original.answer, !tail.isEmpty
        else { return false }
        entries[i].answer = partial + "\n\n" + tail
        entries[i].interruption = nil
        return true
    }

    /// Adds a drawing to an answer that is still the last thing said. The words stay as they were.
    public mutating func illustrate(
        _ answer: Entry, with visual: VisualAttachment, now: Date = .now
    ) -> Bool {
        guard let i = entries.firstIndex(where: \.isAssistant), entries[i] == answer, answer.visual == nil,
            answer.interruption == nil, visual.parentRevision == nil, visual.byteCount <= 32768
        else { return false }
        entries[i].visual = visual
        prune(now: now)
        return entries.contains { $0.visual == visual }
    }

    /// Replace only the provisional drawing from this exact turn, including its inline caption.
    public mutating func selectVisual(_ draft: VisualAttachment, with winner: VisualAttachment) -> Bool {
        guard let i = entries.firstIndex(where: { $0.isAssistant && $0.aboutDrawing != true }),
            entries[i].visual == draft,
            draft.parentRevision == nil, winner.parentRevision == nil,
            draft.flow.scene?.program != nil, winner.flow.scene?.program != nil,
            winner.provider == draft.provider, winner.model == draft.model,
            winner.byteCount <= 32768
        else { return false }
        entries[i].visual = winner
        entries[i].answer = winner.flow.summary
        return true
    }

    /// Preserve turn identity, date and original reply when a background review wins.
    public mutating func refineVisual(_ original: VisualAttachment, with improved: VisualAttachment) -> Bool {
        guard let i = entries.firstIndex(where: { $0.isAssistant && $0.aboutDrawing != true }),
            entries[i].visual == original,
            improved.parentRevision == original.flow.revision, improved.byteCount <= 32768,
            improved.flow.summary == entries[i].answer, improved.provider == original.provider,
            improved.model == original.model
        else { return false }
        // An automatic polish replaces a draft, not the parent the user edited.
        entries[i].visual = VisualAttachment(
            flow: improved.flow, provider: improved.provider,
            model: improved.model, parent: original.parentRevision)
        prune(now: .now)
        return entries.contains { $0.visual?.flow.revision == improved.flow.revision }
    }

    /// Home's Clear all keeps the next ID stable for a request still running.
    public mutating func removeAll() {
        recovery = nil
        entries.removeAll()
        if isPrivate { setAside = [] }
    }

    /// The chat's Clear: drops everything said to the assistant, keeps the dictations. In a
    /// private chat it clears that one only.
    public mutating func removeAssistant() {
        entries.removeAll(where: \.isAssistant)
    }

    /// Drops what's too old, then all but the newest 500 of each kind. A chat's steps and the text
    /// it typed go after a week, like a dictation: only the conversation stays longer.
    public mutating func prune(now: Date = .now) {
        entries = pruned(entries, now: now)
        setAside = setAside.map { pruned($0, now: now) }
    }

    private func pruned(_ list: [Entry], now: Date) -> [Entry] {
        var room = [true: Self.limit, false: Self.limit]
        var entries = list.filter { entry in
            guard now.timeIntervalSince(entry.date) <= (entry.isAssistant ? chatAge : Self.maxAge),
                room[entry.isAssistant, default: 0] > 0
            else { return false }
            room[entry.isAssistant, default: 0] -= 1
            return true
        }
        for i in entries.indices where now.timeIntervalSince(entries[i].date) > Self.maxAge {
            if entries[i].steps != nil { entries[i].steps = [] }
            entries[i].fullTyping = nil
        }
        var remaining = 4 * 1024 * 1024
        for index in entries.indices {
            guard let visual = entries[index].visual else { continue }
            let size = visual.byteCount
            guard size <= 32768 else { entries[index].visual = nil; continue }
            guard size <= remaining else {
                entries[index].visual = nil
                remaining = 0
                continue
            }
            remaining -= size
        }
        return entries
    }
}
