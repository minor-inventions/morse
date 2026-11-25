import Synchronization
import os

/// Times one dictation from key release to paste, span by span. Each span is
/// also an `os_signpost` interval (subsystem `fyi.savi.morse`, category
/// `latency`), so Instruments shows them on a timeline; `summary` is one log
/// line of names and milliseconds. Names and times only: never any text.
/// How Morse measures latency: docs/adr/0006-latency-trace.md.
public final class Trace: Sendable {
    public struct Span: Sendable, Equatable {
        public let name: String
        /// Since the trace began (key release).
        public let start: Duration
        public let length: Duration
    }

    private static let signposter = OSSignposter(subsystem: Log.subsystem, category: "latency")
    private let began: ContinuousClock.Instant
    private let id: OSSignpostID
    private let state: Mutex<(spans: [Span], end: Duration?)>

    /// Starts the clock: call it on key release.
    public init(at began: ContinuousClock.Instant = .now) {
        self.began = began
        self.id = Self.signposter.makeSignpostID()
        self.state = Mutex(([], nil))
    }

    /// Times `work` as the span `name`.
    public func measure<T>(_ name: StaticString, _ work: () throws -> T) rethrows -> T {
        let started = ContinuousClock.now
        let interval = Self.signposter.beginInterval(name, id: id)
        defer {
            Self.signposter.endInterval(name, interval)
            add(name, from: started)
        }
        return try work()
    }

    /// Times async `work` as the span `name`.
    public func measure<T>(
        _ name: StaticString, isolation: isolated (any Actor)? = #isolation, _ work: () async throws -> T
    ) async rethrows -> T {
        let started = ContinuousClock.now
        let interval = Self.signposter.beginInterval(name, id: id)
        defer {
            Self.signposter.endInterval(name, interval)
            add(name, from: started)
        }
        return try await work()
    }

    /// Records a span that began at `started` and ends now, for work timed
    /// across threads (the audio queue, a hop to the main actor).
    public func add(_ name: StaticString, from started: ContinuousClock.Instant) {
        let now = ContinuousClock.now
        let name = "\(name)"
        state.withLock {
            $0.spans.append(Span(name: name, start: began.duration(to: started), length: started.duration(to: now)))
        }
    }

    /// The text is in the app: key release to paste is now.
    public func finish() {
        let now = began.duration(to: .now)
        state.withLock { $0.end = $0.end ?? now }
        Self.signposter.emitEvent("pasted", id: id)
    }

    public var spans: [Span] { state.withLock { $0.spans } }

    /// Key release to `finish()`, or nil before it.
    public var total: Duration? { state.withLock { $0.end } }

    /// One line for the log: "release→paste 212 ms | stop 3, context 0, …".
    /// Time between spans shows as "gap", so the parts add up to the total.
    public var summary: String {
        let (spans, end) = state.withLock { ($0.spans, $0.end) }
        var parts: [String] = []
        var covered = Duration.zero
        for span in spans.sorted(by: { $0.start < $1.start }) {
            let gap = span.start - covered
            if gap >= .milliseconds(1) { parts.append("gap \(gap.milliseconds)") }
            parts.append("\(span.name) \(span.length.milliseconds)")
            covered = max(covered, span.start + span.length)
        }
        if let end, end - covered >= .milliseconds(1) { parts.append("gap \((end - covered).milliseconds)") }
        let total = end.map { "\($0.milliseconds) ms" } ?? "unfinished"
        return "release→paste \(total) | " + parts.joined(separator: ", ")
    }
}
