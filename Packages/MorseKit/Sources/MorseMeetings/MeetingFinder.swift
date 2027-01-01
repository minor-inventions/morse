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
        /// Its search and its place there, so a click meant for an older result opens nothing.
        public let id: [UInt64]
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
    @ObservationIgnored private var prints: MeetingPrints?
    /// Of `prints`, when it was last looked at.
    @ObservationIgnored private var revision: MeetingPrints.Revision?
    @ObservationIgnored private let sleeper: any Sleeper
    @ObservationIgnored private let start: ContinuousClock.Instant
    @ObservationIgnored private var tick: Task<Void, Never>?
    @ObservationIgnored private var warmUp: Task<Void, Never>?
    @ObservationIgnored private(set) var search: Task<Void, Never>?

    public init(sleeper: any Sleeper = .real) {
        self.sleeper = sleeper
        start = sleeper.now
    }

    /// Counts what's ready, then `lines`.
    public var chosen: Int { finder.chosen }
    public var chosenLine: Line? {
        chosen < finder.ready || chosen - finder.ready >= lines.count ? nil : lines[chosen - finder.ready]
    }
    public var picked: Bool { finder.picked }
    public var failed: Bool { finder.failed }
    var searching: Bool { finder.looking }

    public func handle(_ event: Finder.Event) {
        let commands = finder.handle(event, at: now)
        if case .typed = event, !finder.looking || finder.wakes != nil { search?.cancel() }
        if finder.found == 0 { lines = [] }
        for command in commands {
            switch command {
            case .ask(let number): ask(number)
            case .open(let index):
                outcome = index < finder.ready ? .ready(index) : chosenLine.map(Outcome.line)
            case .close: if outcome == nil { outcome = .closed }
            }
        }
        wait()
    }

    public func open(_ line: Line) {
        if let index = lines.firstIndex(of: line) { handle(.click(finder.ready + index)) }
    }

    /// What to search. Lines from before it changed go at once: their meeting may be deleted or written up again.
    public func use(_ meetings: [Meeting], prints: MeetingPrints? = nil) {
        let revision = prints?.revision
        let modelChanged = revision?.model != self.revision?.model || prints !== self.prints
        if modelChanged {
            warmUp?.cancel()
            if let encoder = prints?.encoder {
                // As a passage, it lets dictation go first.
                warmUp = Task { [weak prints] in
                    guard !Task.isCancelled, prints?.revision.model == revision?.model else { return }
                    _ = try? await encoder.passages(["meeting"])
                }
            }
        }
        let changed = meetings != self.meetings
        let refresh = modelChanged || revision != self.revision
        (self.prints, self.revision) = (prints, revision)
        if changed {
            self.meetings = meetings
            handle(.changed)
        } else if refresh && MeetingSearch.hasMeaning(finder.text) {
            search?.cancel()
            handle(.refresh)
        }
    }

    /// Starts over with what's typed, as when what was chosen didn't open. Say again what's ready.
    public func again() {
        let text = finder.text
        stop()
        finder = Finder()
        lines = []
        outcome = nil
        handle(.typed(text))
    }

    /// Call it when the window closes.
    public func stop() {
        tick?.cancel()
        warmUp?.cancel()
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

    /// Words answer at once. What was meant takes the model, which may have to load first.
    private func ask(_ number: UInt64) {
        let (question, meetings) = (finder.text, meetings)
        let (prints, model) = (prints, prints?.revision.model)
        let refreshing = finder.early
        let kept = MeetingSearch.hasMeaning(question) ? prints?.prints(of: meetings) ?? [] : []
        let encoder = kept.contains { $0 != nil } ? prints?.encoder : nil
        search?.cancel()
        search = Task { [weak self] in
            if !refreshing || encoder == nil {
                let worded = await Task.detached(priority: .userInitiated) {
                    Self.find(question, in: meetings, id: [number, 0])
                }.value
                guard !Task.isCancelled else { return }
                self?.take(worded, for: number, early: encoder != nil)
            }
            guard let encoder, !Task.isCancelled else { return }
            guard self?.finder.awaits(number) == true, prints?.revision.model == model else {
                self?.take(nil, for: number)
                return
            }
            let asked = try? await encoder.question(question)
            guard !Task.isCancelled else { return }
            let meant = await Task.detached(priority: .userInitiated) {
                asked.flatMap { Self.find(question, in: meetings, id: [number, 1], asked: $0, prints: kept) }
            }.value
            guard !Task.isCancelled else { return }
            // Cleared or turned off meanwhile: what the words found stays.
            self?.take(prints?.revision.model == model ? meant : nil, for: number)
        }
    }

    private func take(_ found: [Line]?, for number: UInt64, early: Bool = false) {
        if finder.awaits(number), early || found != nil || !finder.early { lines = found ?? [] }
        handle(early ? .early(search: number, found?.count ?? 0) : .found(search: number, found?.count))
    }

    private nonisolated static func find(
        _ question: String, in meetings: [Meeting], id: [UInt64], asked: [Float] = [], prints: [[UInt8]?] = []
    ) -> [Line]? {
        let documents = meetings.map(\.searched)
        guard let all = MeetingSearch.find(question, in: documents, asked: asked, prints: prints) else { return nil }
        return all.enumerated().map { index, found in
            let meeting = meetings[found.document]
            return Line(
                id: id + [UInt64(index)], leads: index == 0 || all[index - 1].document != found.document,
                meeting: meeting.id,
                title: meeting.title, started: meeting.started, line: found.line,
                at: found.line.map { meeting.transcript[$0].start }, speaker: found.speaker, text: found.text)
        }
    }
}
