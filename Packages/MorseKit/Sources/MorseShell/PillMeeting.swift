import Foundation
import MorseMeetings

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

        public let state: State
        public var opened: Bool

        public init(_ state: State, opened: Bool) { (self.state, self.opened) = (state, opened) }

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

        /// What can be pressed, the likeliest last.
        public var actions: [MeetAction] {
            switch state {
            case .offer: [.decline, .take]
            case .starting: []
            case .recording(_, .heard): [.stop]
            case .recording(_, .muted): [.stop, .addNote]
            case .recording(_, .note): [.endNote]
            case .writing: [.dismiss]
            case .ready: [.dismiss, .open]
            case .failed(_, let opens): opens ? [.dismiss, .open] : [.dismiss]
            }
        }

        /// The one to press next, if any. Stopping and dismissing never call for it.
        public var primary: MeetAction? {
            actions.last.flatMap { $0 == .stop || $0 == .dismiss ? nil : $0 }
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
        case take, decline, stop, addNote, endNote, open, dismiss

        public var title: String {
            switch self {
            case .take: "Take notes"
            case .decline: "Not now"
            case .stop: "Stop"
            case .addNote: "Add a note"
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
