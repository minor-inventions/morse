import Foundation
import MorseCore
import MorseText
import Observation

/// Finds meetings as the user types, beside results the search window has without asking, such as apps.
/// `Finder` decides. This keeps its time, runs its searches away from the main thread and holds what they found.
@MainActor
@Observable
public final class MeetingFinder {
    public struct Line: Equatable, Identifiable, Sendable {
        public let id: Int
        /// The first from its meeting.
        public let leads: Bool
        public let meeting: Meeting.ID
        public let title: String
        public let started: Date
        /// Where in the transcript. Nil for the notes, or the meeting itself.
        public let line: Int?
        /// Seconds into the meeting.
        public let at: Double?
        public let speaker: String
        public let text: String
    }

    public enum Outcome: Equatable, Sendable {
        /// The result at this place among those that were ready.
        case ready(Int)
        case line(Line)
        case closed
    }

    public private(set) var lines: [Line] = []
    /// What the window should do now.
    public private(set) var outcome: Outcome?
    private var finder = Finder()
    @ObservationIgnored private var meetings: [Meeting] = []
    @ObservationIgnored private let sleeper: any Sleeper
    @ObservationIgnored private let start: ContinuousClock.Instant
    @ObservationIgnored private var tick: Task<Void, Never>?
    @ObservationIgnored private var search: Task<Void, Never>?

    public init(sleeper: any Sleeper = .real) {
        self.sleeper = sleeper
        start = sleeper.now
    }

    /// Counts what's ready, then `lines`.
    public var chosen: Int { finder.chosen }
    public var chosenLine: Line? { lines.first { finder.ready + $0.id == chosen } }
    public var failed: Bool { finder.failed }
    var searching: Bool { finder.looking }

    public func handle(_ event: Finder.Event) {
        for command in finder.handle(event, at: now) {
            switch command {
            case .ask(let number): ask(number)
            case .open(let index):
                outcome = index < finder.ready ? .ready(index) : .line(lines[index - finder.ready])
            case .close: if outcome == nil { outcome = .closed }
            }
        }
        if finder.text.allSatisfy(\.isWhitespace) { lines = [] }
        wait()
    }

    public func open(_ line: Line) { handle(.click(finder.ready + line.id)) }

    /// What to search. Lines from a deleted meeting go at once.
    public func use(_ meetings: [Meeting]) {
        let same = meetings.map(\.id) == self.meetings.map(\.id)
        self.meetings = meetings
        if !same { again() }
    }

    /// Starts over with what's typed, as when what was chosen didn't open.
    public func again() {
        let (text, ready) = (finder.text, finder.ready)
        stop()
        finder = Finder()
        lines = []
        outcome = nil
        handle(.typed(text))
        handle(.ready(ready))
    }

    /// Call it when the window closes.
    public func stop() {
        tick?.cancel()
        search?.cancel()
    }

    private var now: UInt64 { UInt64(max(0, (sleeper.now - start) / .milliseconds(1))) }

    private func wait() {
        tick?.cancel()
        guard outcome == nil, let wakes = finder.wakes else { return }
        tick = Task { [weak self, sleeper, now = now] in
            try? await sleeper.sleep(for: .milliseconds(wakes > now ? wakes - now : 0))
            if !Task.isCancelled { self?.handle(.tick) }
        }
    }

    private func ask(_ number: UInt64) {
        let (question, meetings) = (finder.text, meetings)
        search?.cancel()
        search = Task { [weak self] in
            let found = await Task.detached(priority: .userInitiated) { Self.find(question, in: meetings) }.value
            guard !Task.isCancelled, let self, finder.awaits(number) else { return }
            lines = found ?? []
            handle(.found(search: number, found?.count))
        }
    }

    /// Notes said while muted stay out, as they do from everything that gets shared.
    private nonisolated static func find(_ question: String, in meetings: [Meeting]) -> [Line]? {
        let documents = meetings.map { meeting in
            MeetingSearch.Document(
                title: meeting.title, lines: meeting.transcript.map { ($0.speaker, $0.text) },
                notes: meeting.notes ?? "")
        }
        guard let all = MeetingSearch.find(question, in: documents) else { return nil }
        return all.enumerated().map { index, found in
            let meeting = meetings[found.document]
            return Line(
                id: index, leads: index == 0 || all[index - 1].document != found.document, meeting: meeting.id,
                title: meeting.title, started: meeting.started, line: found.line,
                at: found.line.map { meeting.transcript[$0].start }, speaker: found.speaker, text: found.text)
        }
    }
}
