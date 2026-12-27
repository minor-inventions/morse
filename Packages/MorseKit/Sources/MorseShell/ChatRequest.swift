import Foundation
import MorseContext
import MorseDo

extension Chat {
    /// One request, from when it's sent until it ends in history or in the open card. It only decides:
    /// the app saves what an ending returns. Each request is a new value, so nothing it did carries over.
    public struct Request: Sendable {
        public enum Kind: Equatable, Sendable {
            case text
            case drawing(VisualRoute)
            case task
            /// More of a stopped reply. It belongs to that reply's entry, so it has no turn of its own.
            case continuing

            /// A request refused before anything routed it. Unless its words already name a task or a
            /// drawing, it's a question.
            public init(_ intent: AssistantIntent?) {
                switch intent {
                case .local, .review, .act, .continueAction: self = .task
                case .draw: self = .drawing(.draw)
                case .edit: self = .drawing(.edit)
                case .answer, .followUp, .clarify, nil: self = .text
                }
            }
        }

        public enum Ending: Equatable, Sendable {
            /// A drawing's caller has already saved it with the drawing.
            case finished(String)
            /// Refused, unclear or broken.
            case failed(String)
            case stopped(String)
            /// Only the card has it: a question back, or a drawing's own caption in place of an answer.
            case shown(String)

            /// A drawing control's reply. Only a question needs an answer, so only that goes to the card.
            public static func control(_ reply: String) -> Ending {
                reply.hasPrefix(VisualPartEdits.whichPart) ? .shown(reply) : .finished(reply)
            }
        }

        public private(set) var kind: Kind
        /// Nil while it runs. The first ending stands.
        public private(set) var ending: Ending?
        /// Work that waits keeps this and hands it back, so an answer that lost its request changes nothing.
        public private(set) var run = UUID()
        /// What the card offers after this ending: Continue, Retry edit or Check Sent.
        public var recovery: Recovery?
        /// The entry of the drawing a failed edit was about, which stays on the card with the failure.
        public private(set) var editedDrawing: Int?
        private var turn: Live
        /// The model selection it was sent under. What the card offers afterward goes to that one only.
        private let generation: Int
        private var front: FrontApp?
        /// A file search or a drawing control: its words stay out of the chat's history.
        private var isLocal: Bool
        private var triedToSend = false
        /// The part of a reply on screen when Stop was clicked.
        private var caption: String?
        /// The pill is showing this ending, so a click on it can still open chat with it.
        private var isInPill = false
        private var isGone = false

        /// End the last request first: its entry takes the next `id`. Continue keeps the offer it's for.
        /// Check Sent stays with the task it's on until a newer entry takes its place.
        public init(
            _ kind: Kind, _ text: String, id: Int, generation: Int, front: FrontApp? = nil, isLocal: Bool = false,
            after last: Request? = nil
        ) {
            self.kind = kind
            self.generation = generation
            self.front = front
            self.isLocal = isLocal
            turn = Live(id: id, request: text, steps: [])
            if let offer = last?.recovery, kind == .continuing || offer.kind == .sent { recovery = offer }
        }

        public var isRunning: Bool { ending == nil }
        /// A local clarification replaces the card but leaves the older history untouched.
        public var needsOpenTarget: Bool {
            guard isLocal else { return false }
            if kind == .task { return true }
            if case .shown = ending { return QuickCommand.reference(IntentPrior.normalized(turn.request)) != nil }
            return false
        }
        public var takesReplies: Bool { isRunning && kind == .task }
        public var route: VisualRoute? {
            if isRunning, case .drawing(let route) = kind { route } else { nil }
        }

        /// The turn under way, for the card.
        public var live: Live? { isRunning && !isLocal && kind != .continuing ? turn : nil }

        /// The ending that history won't hold, for the card until it closes or the next request, and for
        /// chat opened from the pill while that still shows it.
        public var unsaved: Turn? {
            guard !isGone, kind != .continuing, isLocal || kind != .task else { return nil }
            let reply: String
            let interruption: RecentDictations.Interruption?
            switch ending {
            case .failed(let why): (reply, interruption) = (why, .failed)
            case .shown(let words): (reply, interruption) = (words, nil)
            case .finished, .stopped, nil: return nil
            }
            return Turn(
                id: "\(turn.id)", request: turn.request, steps: turn.steps, reply: reply,
                fullTyping: turn.fullTyping, corrections: turn.corrections, interruption: interruption)
        }

        public var stopNotice: String? {
            guard case .stopped = ending else { return nil }
            switch kind {
            case .drawing(.edit): return "Edit stopped. Drawing unchanged."
            case .drawing(.draw): return "Drawing stopped."
            case .drawing, .text: return "Reply stopped."
            case .task, .continuing: return nil
            }
        }

        public mutating func note(route: RequestRoute? = nil, startsTask: Bool? = nil, run: UUID) {
            guard isRunning, run == self.run else { return }
            if let route { turn.requestRoute = route }
            if let startsTask { turn.startsTask = startsTask }
        }

        /// The answer turned out to need a drawing or the Mac. False if it's too late to start one.
        public mutating func handOff(
            to kind: Kind, front: FrontApp? = nil, isLocal: Bool = false, run: UUID
        ) -> Bool {
            guard isRunning, run == self.run, self.kind == .text else { return false }
            self.kind = kind
            self.front = front
            self.isLocal = isLocal
            self.run = UUID()
            return true
        }

        /// A step, and the phase it was carried out in: allowing a countdown is what may have sent mail.
        public mutating func step(
            _ words: String, progress: AgentSession.ChatProgress?, during phase: AgentSession.Phase
        ) {
            guard isRunning else { return }
            if case .confirming(let countdown) = phase, StepWords.isGoingAhead(words), Recovery.mailSend(countdown) {
                triedToSend = true
            }
            turn.record(words, progress: progress)
        }

        public mutating func correct(_ text: String) {
            guard takesReplies else { return }
            turn.correct(text)
        }

        /// Stop was clicked. The session still waits for its worker, whose answer no longer counts.
        public mutating func stopping(at progress: AgentSession.ChatProgress?) {
            guard isRunning else { return }
            if case .caption(let words) = progress { caption = words }
            run = UUID()
        }

        /// An ending the work itself vouches for.
        public mutating func end(_ ending: Ending, run: UUID) -> Save? {
            run == self.run ? finish(ending) : nil
        }

        /// The session's phase. It calls any words an answer returns finished, refusals too, so only
        /// a task's count here. Idle with no ending is an interruption, such as dictation starting.
        /// Once the pill has shown an ending and moves on, only an open card still holds it.
        public mutating func follow(
            _ phase: AgentSession.Phase, detail: String? = nil, cardOpen: Bool
        ) -> Save? {
            let ending: Ending
            switch phase {
            case .thinking, .acting, .confirming: return nil
            case .idle, .listening:
                // A refused handoff goes idle before the pill has its ending, so that one stays.
                if isInPill, !cardOpen { isGone = true }
                isInPill = false
                return phase == .idle ? finish(.stopped("Stopped")) : nil
            case .finished(let words):
                ending = kind == .task ? .finished(words ?? "Done") : .failed(words ?? "Couldn’t finish")
            case .failed(let why): ending = .failed(detail ?? why)
            case .stopped(let why): ending = .stopped(why)
            }
            isInPill = true
            return finish(ending)
        }

        /// A failed edit can be tried again. A Check Sent still on the card stays instead: the mail may
        /// have gone, and the edit can be typed again.
        public mutating func offerRetry(
            _ edit: UUID, _ text: String, of entry: Int, in history: [RecentDictations.Entry]
        ) {
            editedDrawing = entry
            if let recovery, recovery.kind == .sent, recovery.target(in: history, generation: generation) != nil {
                return
            }
            recovery = Recovery(entry: entry, generation: generation, kind: .edit(edit, text))
        }

        public mutating func closeCard() {
            if !isRunning, !isInPill { isGone = true }
        }

        private mutating func finish(_ ending: Ending) -> Save? {
            guard isRunning else { return nil }
            self.ending = ending
            guard !isLocal else { return nil }
            if case .finished = ending { recovery = nil }
            switch (kind, ending) {
            case (.text, .finished(let reply)), (.task, .finished(let reply)):
                return Save(
                    turn: turn, front: front, reply: reply, interruption: nil, recovery: nil, generation: generation)
            case (.task, .failed(let why)):
                return Save(
                    turn: turn, front: front, reply: why, interruption: .failed,
                    recovery: triedToSend ? .sent : nil, generation: generation)
            case (.task, .stopped(let why)):
                let onlyWords = caption != nil && turn.steps.isEmpty && turn.corrections.isEmpty
                return Save(
                    turn: turn, front: front, reply: caption ?? why, interruption: .stopped,
                    recovery: triedToSend ? .sent : onlyWords ? .reply : nil, generation: generation)
            default: return nil
            }
        }

        /// What an ending puts in history.
        public struct Save: Equatable, Sendable {
            public let turn: Live
            public let front: FrontApp?
            public let reply: String
            public let interruption: RecentDictations.Interruption?
            public let recovery: Recovery.Kind?
            let generation: Int

            /// Returns what the card can offer for the new entry.
            public func add(to history: inout RecentDictations) -> Recovery? {
                history.add(
                    turn.request, app: front?.name ?? "", bundleID: front?.bundleID, answer: reply,
                    steps: turn.steps, fullTyping: turn.fullTyping, corrections: turn.corrections,
                    interruption: interruption, startsTask: turn.startsTask, requestRoute: turn.requestRoute)
                guard let recovery, let entry = history.entries.first else { return nil }
                return Recovery(entry: entry.id, generation: generation, kind: recovery)
            }
        }
    }
}
