import MorseContext
import MorseDo
import MorseOverlay

/// Where a computer task works, on screen (`WorkOverlay`): the lit window and companion
/// cursor in Background mode, the takeover edge in Drive, and the countdown's ring at what
/// it's about to act on (`CountdownRing`). Each step's activity arrives from
/// the executor without holding it up; the caret and a focused password field are read here,
/// off the main thread, before the cursor is drawn. A hidden window's live peek is captured
/// by `WindowFeed`, one window at a time, in memory only.
@MainActor
final class DoPresence {
    private let overlay: WorkOverlay = {
        let overlay = WorkOverlay()
        overlay.peekSource = { id, pid, pixels, show in
            WindowFeed.start(window: id, pid: pid, pixels: pixels) { show(PeekFrame($0)) }
        }
        return overlay
    }()
    private var paused = false
    private let ring = CountdownRing()
    private var listening: Task<Void, Never>? {
        willSet { listening?.cancel() }
    }

    /// For one run: what the executor calls with each step, in order, newest kept.
    /// The first step on screen starts the overlay, whatever the pill showed before it.
    func reporter(drive: Bool) -> @Sendable (Activity) -> Void {
        let (stream, sink) = AsyncStream<Activity>.makeStream(bufferingPolicy: .bufferingNewest(2))
        listening = Task { [weak self] in
            for await activity in stream {
                guard !Task.isCancelled else { return }
                guard self?.paused == false else { continue }
                let step = await Self.step(activity)
                guard self?.paused == false else { continue }
                guard !Task.isCancelled, let overlay = self?.overlay else { return }
                overlay.begin(drive ? .drive : .background)
                overlay.act(step)
            }
        }
        return { sink.yield($0) }
    }

    func update(_ phase: AgentSession.Phase, paused: Bool) {
        self.paused = paused
        if paused { overlay.clear() }
        ring.show(phase)
        switch phase {
        case .thinking, .acting: break
        case .confirming: overlay.waiting()
        case .finished:
            listening = nil
            overlay.end(.done)
        case .failed, .stopped:
            listening = nil
            overlay.end(.stopped)
        case .idle, .listening:
            listening = nil
            overlay.clear()
        }
    }

    /// The overlay's step: the caret for typing, and whether the focused field is a password.
    nonisolated static func step(_ activity: Activity) async -> WorkOverlay.Step {
        var caret: CGRect?
        var password = false
        if let pid = activity.pid {
            (password, caret) = await Task.detached {
                if activity.kind == .type { return ScreenReader.caret(pid: pid) }
                return (FocusedField.isPassword(in: pid), nil)
            }.value
        }
        let kind: WorkOverlay.Step.Kind =
            switch activity.kind {
            case .point: .point
            case .click: .click
            case .type: .type
            case .scroll: .scroll
            case .wait: .wait
            }
        return WorkOverlay.Step(
            kind, point: activity.point, control: activity.control, caret: caret, pid: activity.pid,
            window: activity.window, secrets: activity.secrets, others: activity.others, password: password)
    }
}

extension WindowFeed: @retroactive PeekFeed {}
