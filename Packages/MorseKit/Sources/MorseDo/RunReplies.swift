import Synchronization

/// One session run. The composer submits on the main actor, while the planner and the
/// gate check for a change of plan off it. Only a new planner turn takes the words.
final class RunReplies: Sendable {
    @TaskLocal static var current: RunReplies?

    private struct State {
        var pending: [String] = []
        var planning = false
        var destinations: [String]?
        var opened = 0
        var lastVerified: String?
        var possibleInput = false
        var motion: RunPause?
        var pointerYielded = false
        var takeover = false
        var pointerTarget: CuaWindowRef?
        var pause: RunPause?
        var interrupted: Bool { pause != nil || motion != nil }
        var closed = false
        var stopped = false
        var attempted: String?
        var reading: Task<Void, Never>?
    }
    private let state = Mutex(State())

    private let drift: (@MainActor @Sendable () -> Void)?

    init(drift: (@MainActor @Sendable () -> Void)? = nil) { self.drift = drift }

    // A cursor sample can beat the AppKit notification. Block the worker until
    // the main actor has started the same quiet period as a monitored move.
    func cursorDrifted() {
        guard let drift, let hold = moved(onlyIfIdle: true) else { return }
        Task { @MainActor in
            drift()
            hold.resume()
        }
    }

    var pointerTarget: CuaWindowRef? {
        get { state.withLock { $0.pointerTarget } }
        set { state.withLock { $0.pointerTarget = newValue } }
    }

    var attempted: String? { state.withLock { $0.attempted } }
    /// The attempt and a stop race under the same lock. Only one can win.
    func claimAttempt(app: String) -> Bool {
        state.withLock {
            guard !$0.stopped, $0.attempted == nil, $0.pending.isEmpty, !$0.interrupted else { return false }
            $0.attempted = app
            return true
        }
    }

    func stop() -> String? {
        state.withLock {
            $0.stopped = true
            return $0.attempted
        }
    }

    // Motion invalidates the observation immediately. Keep it latched until the
    // worker consumes it, even if the pointer went quiet during a slow gate.
    func moved(onlyIfIdle: Bool = false) -> RunPause? {
        let next = RunPause()
        let accepted = state.withLock { state in
            guard !state.closed, !state.stopped, state.attempted == nil else { return false }
            if onlyIfIdle, state.motion != nil { return false }
            state.motion?.resume()
            state.pointerYielded = true
            state.motion = next
            return true
        }
        guard accepted else { return nil }
        stopListening()
        return next
    }

    var pointerYielded: Bool { state.withLock { $0.pointerYielded } }
    func takeOver() { state.withLock { $0.takeover = true } }
    var displaced: Bool { state.withLock { $0.motion != nil || $0.takeover } }

    func waitForPointer() async throws -> Bool {
        var yielded = false
        while let motion = state.withLock({ $0.motion }) {
            yielded = true
            try await motion.wait()
            state.withLock { if $0.motion === motion { $0.motion = nil } }
        }
        return yielded
    }

    var paused: Bool { state.withLock { $0.interrupted } }
    var pending: Bool { state.withLock { !$0.pending.isEmpty || $0.interrupted } }

    func beginPlanning() { state.withLock { $0.planning = true } }

    var isWorkflow: Bool { state.withLock { $0.destinations != nil } }

    func beginWorkflow(_ workflow: Workflow.Replay) {
        let names = workflow.targets.map { target in
            if case .app(let name) = target { return name }
            return "web search"
        }
        state.withLock { $0.destinations = names }
    }

    func openedDestination() { state.withLock { $0.opened += 1 } }

    func verified(_ command: AgentCommand) {
        let step: String
        if case .typeInto(let number, _) = command {
            step = "text entered in field #\(number)"
        } else {
            step = command.verb
        }
        state.withLock { $0.lastVerified = step }
    }

    func possibleInput() { state.withLock { $0.possibleInput = true } }

    var summary: String {
        state.withLock { state in
            if let names = state.destinations {
                let opened = names.prefix(state.opened).joined(separator: ", ")
                let left = names.dropFirst(state.opened).joined(separator: ", ")
                return
                    "Opened: \(opened.isEmpty ? "none" : opened). Still unconfirmed: \(left.isEmpty ? "none" : left)."
            }
            let last = state.lastVerified.map { "Last verified: \($0)." } ?? "No step verified yet."
            let warning = state.possibleInput ? " An action may have happened." : ""
            return last + warning + " Remaining steps unknown."
        }
    }

    func pause() -> RunPause? {
        let pause = RunPause()
        let accepted = state.withLock { state in
            guard state.planning || state.destinations != nil, !state.closed, !state.stopped, state.pause == nil else {
                return false
            }
            state.pause = pause
            return true
        }
        guard accepted else { return nil }
        stopListening()
        return pause
    }

    func waitForResume() async throws -> Bool {
        guard let pause = state.withLock({ $0.pause }) else { return false }
        try await pause.wait()
        state.withLock { $0.pause = nil }
        return true
    }

    func submit(_ text: String) -> Bool {
        let (accepted, reading) = state.withLock { state -> (Bool, Task<Void, Never>?) in
            guard !state.closed, !state.stopped, state.pause == nil, state.destinations == nil else {
                return (false, nil)
            }
            state.pending.append(text)
            return (true, state.reading)
        }
        reading?.cancel()
        return accepted
    }

    /// Only the planner stream is interruptible. The executor stays on the run's own
    /// task so a reply never cancels a click, drag or typing already under way.
    typealias Stream = AsyncThrowingStream<String, any Error>

    func listen(_ source: Stream) -> Stream {
        let (stream, output) = Stream.makeStream()
        let reading = Task {
            do {
                for try await piece in source {
                    if Task.isCancelled { break }
                    output.yield(piece)
                }
                output.finish()
            } catch {
                output.finish(throwing: Task.isCancelled ? nil : error)
            }
        }
        let interrupt = state.withLock {
            $0.reading = reading
            return !$0.pending.isEmpty || $0.interrupted
        }
        if interrupt { reading.cancel() }
        return stream
    }

    func stopListening() {
        let reading = state.withLock { state in
            defer { state.reading = nil }
            return state.reading
        }
        reading?.cancel()
    }

    func take() -> [String] {
        state.withLock { state in
            defer { state.pending.removeAll() }
            return state.pending
        }
    }

    /// Failures and stops end the run even when input was queued.
    func close() {
        state.withLock { $0.closed = true }
    }

    /// Either the reply wins and the run plans again, or the ending wins and the
    /// composer keeps the draft. Never acknowledge a reply after committing to finish.
    func finishIfEmpty() -> Bool {
        state.withLock {
            guard $0.pending.isEmpty, !$0.interrupted else { return false }
            $0.closed = true
            return true
        }
    }
}
