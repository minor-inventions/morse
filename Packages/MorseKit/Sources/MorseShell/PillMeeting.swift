import Foundation
import MorseMeetings
import MorseTextCore

extension Pill {
    /// What meeting notes say in the pill. A call can last hours, so each state opens for a moment, then
    /// stays as small as Morse at rest until the pointer is over it.
    public struct Meet: Equatable, Sendable {
        public enum State: Equatable, Sendable {
            /// A call started, in this app.
            case offer(String)
            case starting
            case recording(since: Date, Voice)
            case writing
            /// The notes are written: the meeting's title.
            case ready(String)
            /// What went wrong, and whether there's a meeting to open.
            case failed(String, opens: Bool)
        }

        /// Where what the user says goes now.
        public enum Voice: Equatable, Sendable { case heard, muted, note }

        /// Safe to show on a shared screen. A note's contents stay in its editor.
        public enum Feedback: Equatable, Sendable {
            /// The time distinguishes taps even after the mark reaches maximum emphasis.
            case marked(emphasis: Double, at: Date, from: MarkReaction)
            case saved

            public static func highlighted(_ emphasis: Double, at: Date = .now, after previous: Feedback? = nil) -> Self
            {
                .marked(emphasis: emphasis, at: at, from: previous?.reaction(at: at) ?? .still)
            }

            public func reaction(at date: Date, reduced: Bool = false) -> MarkReaction {
                guard case .marked(let emphasis, let at, let prior) = self else { return .still }
                return MarkReaction(
                    emphasis: emphasis, elapsed: date.timeIntervalSince(at), reduced: reduced, from: prior)
            }

            public var words: String {
                switch self {
                case .marked: "Marked"
                case .saved: "Note saved"
                }
            }
        }

        public struct MarkReaction: Equatable, Sendable {
            public static let still = MarkReaction()
            private var pose = [Double](repeating: 0, count: 9)
            public private(set) var duration: TimeInterval = 0
            public var glance: Double { pose[0] }
            public var rise: Double { pose[1] }
            public var wide: Double { pose[2] }
            public var nod: Double { pose[3] }
            public var relax: Double { pose[4] }
            public var tilt: Double { pose[5] }
            public var push: Double { pose[6] }
            public var lift: Double { pose[7] }
            public var accent: Double { pose[8] }

            private init() {}

            fileprivate init(emphasis: Double, elapsed: TimeInterval, reduced: Bool, from prior: Self) {
                pose = prior.pose
                let strength = UInt64((min(1, max(0, emphasis)) * 1000).rounded())
                let ms = UInt64((min(60, max(0, elapsed)) * 1000).rounded())
                let length = morse_text_highlight_reaction(strength, ms, reduced ? 1 : 0, &pose, pose.count)
                if !reduced && ms < length && strength > 250 { duration = Double(length) / 1000 }
            }
        }

        public enum Panel: UInt32, Sendable { case compact, typing, ready, speaking, confirm }
        public var quick = false
        public var stopping = false
        public var panel: Panel {
            guard case .recording(_, let voice) = state else { return .compact }
            let value = morse_text_highlight_panel(
                stopping ? 1 : 0, quick ? 1 : 0, voice == .note ? 1 : 0, voice == .muted ? 1 : 0)
            return Panel(rawValue: value) ?? .compact
        }

        public let state: State
        public var opened: Bool
        public var feedback: Feedback?

        public init(_ state: State, opened: Bool, feedback: Feedback? = nil) {
            self.state = state
            self.opened = opened
            self.feedback = feedback
        }

        public init(_ state: State, opened: Bool, continuing previous: Self?) {
            self.init(state, opened: opened || previous?.opened == true)
            if case .recording(let since, _) = state, case .recording(let start, _) = previous?.state, since == start {
                feedback = previous?.feedback
                stopping = previous?.stopping == true
                quick = previous?.quick == true
            }
        }

        /// How long a new state stays open: long enough to answer, or to notice.
        public var opensFor: Duration {
            switch state {
            case .offer, .ready, .failed: .seconds(30)
            case .starting, .recording, .writing: .seconds(6)
            }
        }

        /// The words beside the buttons. A recording also shows how long it's been.
        public var words: String {
            switch state {
            case .offer(let app): "\(app). Take notes?"
            case .starting: "Starting…"
            case .recording(_, .heard): "Taking notes"
            case .recording(_, .muted): "You’re muted"
            case .recording(_, .note): "Say your note"
            case .writing: "Writing your notes…"
            case .ready(let title): "Notes ready: \(title)"
            case .failed(let why, _): why
            }
        }

        /// Keep the two shortcuts together, in the same order, whatever the call's mute state.
        public var actions: [MeetAction] {
            switch state {
            case .offer: [.decline, .take]
            case .starting: []
            case .recording(_, .heard): [.highlight, .quickNote, .stop]
            case .recording(_, .muted): [.highlight, .quickNote, .addNote, .stop]
            case .recording(_, .note): [.highlight, .quickNote, .endNote, .stop]
            case .writing: [.dismiss]
            case .ready: [.dismiss, .open]
            case .failed(_, let opens): opens ? [.dismiss, .open] : [.dismiss]
            }
        }

        /// The one to press next, if any. Stopping and dismissing never call for it.
        public var primary: MeetAction? {
            switch state {
            case .recording(_, .note): .endNote
            case .recording: .highlight
            case .offer: .take
            case .ready, .failed(_, opens: true): .open
            case .starting, .writing, .failed: nil
            }
        }

        /// What a recording has already opened for. People mute all the time, so each change opens once in a
        /// meeting, and after that only his mark changes.
        public struct Seen: Sendable {
            private var since: Date?
            private var voices: Set<Voice> = []

            public init() {}

            public mutating func opens(_ state: State) -> Bool {
                guard case .recording(let since, let voice) = state else { return true }
                if since != self.since { (self.since, voices) = (since, []) }
                return voices.insert(voice).inserted
            }
        }
    }

    public enum MeetAction: Hashable, Sendable {
        case take, decline, stop, confirmStop, cancelStop, highlight, quickNote, addNote, endNote, open, dismiss

        public var title: String {
            switch self {
            case .take: "Take notes"
            case .decline: "Not now"
            case .stop, .confirmStop: "Stop"
            case .cancelStop: "Cancel"
            case .highlight: "Mark"
            case .quickNote: "Quick note"
            case .addNote: "Voice note"
            case .endNote: "Done"
            case .open: "Open"
            case .dismiss: "Dismiss"
            }
        }
    }
}

extension Pill.Meet.State {
    /// Nil when meeting notes have nothing to say.
    @MainActor public init?(_ notes: Meetings) {
        if let meeting = notes.recording {
            self = .recording(since: meeting.started, notes.noting ? .note : notes.muted ? .muted : .heard)
        } else if notes.starting {
            self = .starting
        } else if let offer = notes.offer {
            self = .offer(MeetingPlatform.named(offer.platform).map { "\($0.name) call" } ?? "Call")
        } else if let notice = notes.notice {
            let meeting = notes.all.first { $0.id == notice.meeting }
            let cut = meeting?.cutShort == true
            switch notice.state {
            // Losing the rest of a call matters more than what's being done with the start of it.
            case .writing where cut && notes.problem != nil: self = .failed(notes.problem ?? "", opens: false)
            case .ready where cut: self = .failed("Your notes stop early: the recording was cut short", opens: true)
            case .writing: self = .writing
            case .ready: self = .ready(meeting?.title ?? "Meeting")
            case .failed: self = .failed("Couldn’t write your notes", opens: true)
            }
        } else if let problem = notes.problem {
            self = .failed(problem, opens: false)
        } else {
            return nil
        }
    }
}
