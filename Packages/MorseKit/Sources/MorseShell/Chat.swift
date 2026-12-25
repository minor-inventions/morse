import Foundation
import MorseDo

/// The chat with the assistant: what floats above the card when the pill is clicked, and the
/// earlier exchanges a follow-up carries. Both come from the assistant's entries in history
/// (`RecentDictations`), kept only on this Mac, so clearing it clears the chat.
public enum Chat {
    /// One exchange: what the user asked, the steps Morse took, and its reply.
    public struct Turn: Equatable, Sendable, Identifiable {
        public fileprivate(set) var id: String
        /// The day's label ("Today"), on the first turn of each day shown.
        public fileprivate(set) var day: String?
        public let request: String
        public let corrections: [RecentDictations.Correction]
        public let steps: [String]
        public let fullTyping: [Int: String]
        public let driving: Bool
        /// Nil while it runs.
        public let reply: String?
        public let interruption: RecentDictations.Interruption?
        public fileprivate(set) var visual: VisualAttachment?
        public fileprivate(set) var previousVisuals: [VisualAttachment] = []
        /// Under way, the action anchors the timeline. Afterward the reply comes first.
        public let live: Bool
        private let progress: AgentSession.ChatProgress?
        /// When the reply asks the user to choose: the answers, as buttons under it. Only on
        /// the newest turn, while nothing runs; a click sends the choice as the next request.
        public let choices: [String]

        public init(
            id: String, day: String? = nil, request: String, steps: [String], reply: String?,
            visual: VisualAttachment? = nil, live: Bool = false,
            progress: AgentSession.ChatProgress? = nil, choices: [String] = [],
            fullTyping: [Int: String] = [:], driving: Bool = false, corrections: [RecentDictations.Correction] = [],
            interruption: RecentDictations.Interruption? = nil
        ) {
            self.id = id
            self.day = day
            self.request = request
            self.steps = steps
            self.reply = reply
            self.interruption = interruption
            self.visual = visual
            self.live = live
            self.progress = progress
            self.choices = choices
            self.fullTyping = fullTyping
            self.driving = driving
            self.corrections = corrections
        }

        /// Only the newest turn follows the pill. The saved answer can be fuller than its
        /// one-line ending, especially when a task fails.
        public func message(during pill: Pill?) -> Message? {
            if case .assistant(.ended(_, let summary)) = pill {
                let answer = reply ?? summary
                return Message(text: answer.allSatisfy(\.isWhitespace) ? "Done" : answer, state: .ended)
            }
            if let reply { return Message(text: reply, state: .saved) }
            guard live, case .assistant(let assist) = pill else { return nil }
            switch assist {
            case .working(let fallback), .saying(let fallback, _):
                switch progress {
                case .thinking: return Message(text: "Thinking…", state: .thinking)
                case .waiting: return Message(text: "Waiting for a response…", state: .waiting)
                case .typing(let step):
                    return Message(text: step, state: .working, typingIndex: steps.indices.last)
                case .step(let step): return Message(text: step, state: .working)
                case .preview(let text): return Message(text: text, state: .preview)
                case .caption(let words): return Message(text: words, state: .saying)
                case nil: return Message(text: fallback, state: .working)
                }
            case .confirming(let label, let remaining):
                return Message(text: label, state: .countdown(remaining: remaining))
            case .listening, .ended: return nil
            }
        }

        /// Don't mark the current step as done just above itself. Keep the safety record
        /// visible even while the step is going ahead.
        public func chips(above message: Message?) -> ArraySlice<String> {
            if live, message?.state == .working, let last = steps.last, progress != nil || last == message?.text,
                !StepWords.isGoingAhead(last)
            {
                return steps.dropLast()
            }
            return steps[...]
        }

        public enum Status: Equatable, Sendable { case stopped, failed, waiting }

        /// A countdown permits an attempt. It cannot establish delivery or success.
        public func status(during pill: Pill?) -> Status? {
            if case .assistant(.ended(let ending, _)) = pill {
                if ending == .failed { return .failed }
                if ending == .stopped { return .stopped }
            }
            if interruption == .failed { return .failed }
            if interruption == .stopped { return .stopped }
            return choices.isEmpty ? nil : .waiting
        }

        public struct Segment {
            public let request: String
            public let steps: ArraySlice<String>
            public var countdownLabels: [String] {
                steps.compactMap(StepWords.countdownTarget)
            }
            public var riskyIndices: [Int] { steps.indices.filter { StepWords.isGoingAhead(steps[$0]) } }
        }

        /// Keep each correction beside the steps that followed it. Slices retain the
        /// original indices for expanding a typing step in the middle of the turn.
        public func segments(above message: Message?) -> [Segment] {
            var remaining = chips(above: message)
            var text = request
            var result: [Segment] = []
            for change in corrections {
                let end = min(remaining.endIndex, max(remaining.startIndex, change.afterSteps))
                result.append(Segment(request: text, steps: remaining[..<end]))
                remaining = remaining[end...]
                text = change.text
            }
            return result + [Segment(request: text, steps: remaining)]
        }
    }

    /// One row throughout a request, from the first step to the reply in history.
    public struct Message: Equatable, Sendable {
        public enum State: Equatable, Sendable {
            case thinking, working, waiting, preview, saying, countdown(remaining: Int), ended, saved
        }

        public let text: String
        public let state: State
        public private(set) var typingIndex: Int? = nil
        public var activity: Message {
            state == .preview ? Message(text: "Drawing…", state: .working) : self
        }
        public var inProgress: Bool {
            state == .preview || state == .thinking || state == .working || state == .waiting || state == .saying
        }
    }

    /// The request under way, for the chat while it runs.
    public struct Live: Equatable, Sendable {
        public let id: Int
        public var request: String
        public private(set) var corrections: [RecentDictations.Correction] = []

        public mutating func correct(_ text: String) {
            corrections.append(.init(text, afterSteps: steps.count))
        }

        public var startsTask = false
        public var requestRoute: RequestRoute?
        public var steps: [String]
        public private(set) var fullTyping: [Int: String] = [:]
        public var driving = false
        /// The last step or caption, in run order.
        public var progress: AgentSession.ChatProgress?

        public mutating func record(_ preview: String, progress: AgentSession.ChatProgress?) {
            if case .typing(let full) = progress {
                fullTyping[steps.count] = full
            } else if steps.last == preview, corrections.last?.afterSteps != steps.count {
                return
            }
            steps.append(preview)
        }

        public init(id: Int, request: String, steps: [String], progress: AgentSession.ChatProgress? = nil) {
            self.id = id
            self.request = request
            self.steps = steps
            self.progress = progress
        }
    }

    /// The most turns shown: fewer, with room, rather than many squeezed in.
    public static let shown = 6

    /// The answers Morse's last question offers, and the history entry it was the reply of. Kept
    /// in memory only: after a relaunch the question reads as text, answered by typing.
    public struct Choices: Equatable, Sendable {
        public var entry: Int
        public var answers: [String]
        let readOnly: Bool
        /// The question a look at the screen would answer, or the task to do, when that is the button. The click
        /// carries the question itself, so it works even where chat history isn't sent.
        public let look: Look?
        public var buttons: [String] { readOnly ? [] : answers }

        public struct Look: Equatable, Sendable {
            public let question: String
            /// The route that led to the offer, for exports.
            public let before: AssistantIntent
            /// The button does the task instead of only looking.
            public let acts: Bool

            public init(question: String, before: AssistantIntent, acts: Bool = false) {
                self.question = question
                self.before = before
                self.acts = acts
            }
        }

        public init(entry: Int, offering look: Look) {
            self.entry = entry
            answers = [look.acts ? AssistantReply.actButton : AssistantReply.offerButton]
            readOnly = false
            self.look = look
        }

        public init(entry: Int, answers: [String], readOnly: Bool = false) {
            look = nil
            self.entry = entry
            self.answers = answers
            self.readOnly = readOnly
        }
    }

    /// A text turn changes the bottom of the transcript, not the owner of the inline drawing.
    public static func inlineDrawing(in turns: [Turn]) -> Turn? {
        turns.last { $0.visual != nil }
    }

    /// Oldest first: the newest `shown` exchanges in `history` (newest first, as kept), then
    /// the one under way, or the last one's ending when history won't hold it (`Request.unsaved`).
    /// `choices` go on their entry's turn when it's the newest and nothing runs. `keeping` is an older
    /// entry the card can't lose: the drawing of a failed edit.
    public static func turns(
        history: [RecentDictations.Entry], live: Live? = nil, unsaved: Turn? = nil, choices: Choices? = nil,
        keeping: Int? = nil, now: Date = .now,
        calendar: Calendar = .current
    ) -> [Turn] {
        var turns: [Turn] = []
        var day: Date?
        func label(for date: Date) -> String? {
            let start = calendar.startOfDay(for: date)
            guard start != day else { return nil }
            day = start
            return Self.label(start, now: now, calendar: calendar)
        }
        let said = history.filter(\.isAssistant)
        let room = live == nil && unsaved == nil ? shown : shown - 1
        var kept = Array(said.prefix(room))
        // A long discussion of a drawing doesn't push the drawing itself out of the card.
        let discussed = kept.last?.aboutDrawing == true
        let older = said.dropFirst(room)
        if let entry = older.first(where: { $0.id == keeping })
            ?? older.first(where: { discussed && $0.visual != nil })
        {
            kept[room - 1] = entry
        }
        let newest = history.first(where: \.isAssistant)?.id
        for entry in kept.reversed() {
            let current =
                live == nil && unsaved == nil && entry.id == newest && entry.id == choices?.entry
                && answerable(entry, now: now)
            let offered = current ? choices : nil
            var reply = entry.answer.flatMap { $0.isEmpty ? nil : $0 }
            if let offered, offered.readOnly, !offered.answers.isEmpty {
                reply = ([reply].compactMap { $0 } + offered.answers).joined(separator: "\n")
            }
            turns.append(
                Turn(
                    id: "\(entry.id)", day: label(for: entry.date), request: entry.text, steps: entry.steps ?? [],
                    reply: reply, visual: entry.visual, choices: offered?.buttons ?? [],
                    fullTyping: entry.fullTyping ?? [:], corrections: entry.corrections ?? [],
                    interruption: entry.interruption))
        }
        if let live {
            turns.append(
                Turn(
                    id: "\(live.id)", day: label(for: now), request: live.request, steps: live.steps, reply: nil,
                    live: true, progress: live.progress, fullTyping: live.fullTyping, driving: live.driving,
                    corrections: live.corrections)
            )
        } else if var unsaved {
            unsaved.day = label(for: now)
            // It has the next entry's id, like the live turn it was. An answer saved since took that.
            if turns.contains(where: { $0.id == unsaved.id }) { unsaved.id += "-unsaved" }
            turns.append(unsaved)
        }
        var visible = Array(turns.suffix(shown))
        if let index = visible.lastIndex(where: { $0.visual != nil }), let visual = visible[index].visual {
            let previous = visual.ancestors(in: history)
            visible[index].previousVisuals = previous
            // An edited drawing moves to the newest turn. An answer it illustrated keeps its words.
            for i in visible.indices.dropLast(visible.count - index) {
                guard let old = visible[i].visual, previous.contains(old), visible[i].reply != old.flow.summary
                else { continue }
                visible[i].visual = nil
            }
        }
        return visible
    }

    /// Whether a question's answers may still be clicked: while an answer would go as a
    /// follow-up, with the question. Past `followUpWindow` the planner would get the answer alone.
    public static func answerable(_ asked: RecentDictations.Entry, now: Date) -> Bool {
        now.timeIntervalSince(asked.date) <= followUpWindow
    }

    static func label(_ day: Date, now: Date, calendar: Calendar) -> String {
        if calendar.isDate(day, inSameDayAs: now) { return "Today" }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
            calendar.isDate(day, inSameDayAs: yesterday)
        {
            return "Yesterday"
        }
        return day.formatted(.dateTime.weekday(.wide).day().month(.abbreviated))
    }

    /// What a finished run's folded steps say: "1 step", "4 steps".
    public static func folded(_ count: Int) -> String { count == 1 ? "1 step" : "\(count) steps" }

    /// A request soon after another is a follow-up ("now send it"): within this long of the
    /// last one, the earlier requests and replies go with it.
    public static let followUpWindow: TimeInterval = 10 * 60
    /// The most earlier exchanges a follow-up carries.
    public static let followUpMost = 3

    /// What the planner gets for `request`: the request alone, or after the earlier requests
    /// Morse carried out in this conversation and its replies, as text. A conversation is
    /// requests each within `followUpWindow` of the next, or within `threadGap` when `fromReply`:
    /// a text reply that saw the longer conversation chose to act on it, so a new subject doesn't cut it either. Never steps or anything on screen.
    public static func task(
        _ request: String, history: [RecentDictations.Entry], fromReply: Bool = false, now: Date = .now
    ) -> String {
        let window = fromReply ? threadGap : followUpWindow
        var earlier: [RecentDictations.Entry] = []
        var after = now
        for entry in history where entry.steps != nil && entry.aboutDrawing != true {
            guard after.timeIntervalSince(entry.date) <= window, earlier.count < followUpMost else { break }
            earlier.append(entry)
            if entry.startsTask == true, !fromReply { break }
            after = entry.date
        }
        guard !earlier.isEmpty else { return request }
        var lines = ["Earlier in this conversation, oldest first:"]
        for entry in earlier.reversed() {
            lines.append("- The user asked: \(entry.text)")
            for change in entry.corrections ?? [] { lines.append("  The user added: \(change.text)") }
            if let answer = entry.answer, !answer.isEmpty { lines.append("  You replied: \(answer)") }
        }
        lines.append("Now the user asks: \(request)")
        return lines.joined(separator: "\n")
    }
}
