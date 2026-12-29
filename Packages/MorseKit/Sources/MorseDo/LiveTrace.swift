import Foundation

/// A request's steps in words, for `just live-do` only: each line the planner wrote and what
/// came of it, so a suite run that fails can say why. It holds what the request said, so only
/// a live-test build writes it, only to the file live-do names (in its own temporary folder),
/// owner-only, and live-do deletes it once read. Never the screen or its picture, and never
/// the planner's words once it has read the calendar or opened Gmail: they can name the user's
/// events and mail.
public struct LiveTrace: Sendable {
    @TaskLocal static var current: LiveTrace?
    func delivery(_ event: String) { append(Line(step: event, at: 0)) }

    public let url: URL

    public init(url: URL) {
        self.url = url
    }

    public struct Line: Codable, Sendable, Equatable {
        /// `heard`, `observe`, `request`, `first_text`, `ran`, `refused`, `unreadable`, `reply_end`, `answer`, `offer`.
        public var step: String
        public var turn: Int?
        public var at: Int
        public var took: Int?
        /// The planner's line, for `ran`, `refused` and `unreadable`. A `calendar add` keeps no title.
        public var line: String?
        /// What came of it: the effect, or why not.
        public var result: String?
        /// For `observe`: the app looked at, its control count and what was missing.
        public var app: String?
        public var controls: Int?
        public var gaps: [String]?
    }

    /// The line without what it would put on the calendar. Read from the words, not the parsed
    /// command, so a `calendar add` that couldn't be read keeps nothing either.
    static func kept(_ text: String) -> String {
        let words = text.split(maxSplits: 2, whereSeparator: \.isWhitespace).map { $0.lowercased() }
        guard words.first == "calendar", words.count > 1, !["find", "move", "show", "open"].contains(words[1]) else {
            return text
        }
        return "calendar add (details left out)"
    }

    static func line(_ event: AgentRun.Event) -> Line {
        switch event {
        case .observed(let seen, let turn, let at, let took):
            Line(
                step: "observe", turn: turn, at: at, took: took, app: seen.app, controls: seen.controls.count,
                gaps: seen.gaps)
        case .requested(let turn, let at): Line(step: "request", turn: turn, at: at)
        case .firstText(let turn, let at): Line(step: "first_text", turn: turn, at: at)
        case .ran(_, let text, let effect, let at): Line(step: "ran", at: at, line: kept(text), result: effect)
        case .refused(_, let text, let refusal, let at):
            Line(step: "refused", at: at, line: kept(text), result: refusal.reason)
        case .unreadable(let text, let error, let at):
            Line(step: "unreadable", at: at, line: kept(text), result: error.reason)
        case .replyEnded(let turn, let at): Line(step: "reply_end", turn: turn, at: at)
        }
    }

    /// The line with the planner's own words left out: what it quotes, opens or writes unreadably.
    /// Numbers, keys and `calendar` lines stay, to say why a run failed.
    static func withoutWords(_ event: AgentRun.Event) -> Line {
        var line = line(event)
        let left = "(words left out)"
        switch event {
        case .ran(let command, let text, _, _) where hasWords(command, text):
            // What a step did can repeat its words.
            line.line = command.verb + " " + left
            line.result = nil
        case .refused(let command, let text, _, _) where hasWords(command, text):
            line.line = command.verb + " " + left
            if case .open = command { line.result = nil }
            if case .choose = command { line.result = nil }
        // A menu's options, named to the planner.
        case .refused(_, _, let refusal, _) where refusal.reason.contains("\""): line.result = nil
        case .unreadable: line.line = left
        default: break
        }
        return line
    }

    private static func hasWords(_ command: AgentCommand, _ text: String) -> Bool {
        switch command {
        case .calendar: false
        case .open: true
        default: text.contains("\"")
        }
    }

    /// Appends the event; a trace never stops a run.
    public func add(_ event: AgentRun.Event, mailOrCalendarRead: Bool = false) {
        append(mailOrCalendarRead ? Self.withoutWords(event) : Self.line(event))
    }

    /// The request as it was transcribed, so a word misheard isn't taken for a bad plan.
    public func heard(_ words: String) { append(Line(step: "heard", at: 0, line: words)) }

    /// A reply in words, from a request that needed no steps.
    public func answered(_ words: String) { append(Line(step: "answer", at: 0, line: words)) }

    /// An offer to look or to act, which isn't a question about the request.
    public func offered(_ words: String) { append(Line(step: "offer", at: 0, line: words)) }

    /// A request for focus ends the session but doesn't complete a browser shortcut.
    func browserBlocked() { append(Line(step: "browser_blocked", at: 0)) }

    func browserRead(at: Int, took: Int, outcome: BrowserOutcome? = nil) {
        append(
            Line(
                step: outcome == nil ? "browser_before" : "browser_outcome", at: at, took: took,
                result: outcome?.rawValue))
    }

    private func append(_ line: Line) {
        guard var data = try? StepLog.encoder.encode(line) else { return }
        data.append(UInt8(ascii: "\n"))
        let descriptor = open(url.path, O_WRONLY | O_CREAT | O_APPEND, 0o600)
        guard descriptor >= 0 else { return }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        try? handle.write(contentsOf: data)
        try? handle.close()
    }

    /// Every line kept, oldest first.
    public func load() -> [Line] {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return text.split(separator: "\n").compactMap { try? JSONDecoder().decode(Line.self, from: Data($0.utf8)) }
    }
}
