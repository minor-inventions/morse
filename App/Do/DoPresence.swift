import MorseContext
import MorseDo
import MorseOverlay

/// Where a computer task works, on screen (`WorkOverlay`): the lit window and companion
/// cursor in Background mode, the takeover edge in Drive, and the countdown's ring at what
/// it's about to act on (`CountdownRing`). Each step's activity arrives from
/// the executor without holding it up; the caret and a focused password field are read here,
/// off the main thread, before the cursor is drawn.
@MainActor
final class DoPresence {
    private let overlay = WorkOverlay()
    private let ring = CountdownRing()
    private var listening: Task<Void, Never>? {
        willSet { listening?.cancel() }
    }

    /// For one run: what the executor calls with each step, in order, newest kept.
    func reporter() -> @Sendable (Activity) -> Void {
        let (stream, sink) = AsyncStream<Activity>.makeStream(bufferingPolicy: .bufferingNewest(2))
        listening = Task { [weak self] in
            for await activity in stream {
                guard !Task.isCancelled else { return }
                let step = await Self.step(activity)
                guard !Task.isCancelled else { return }
                self?.overlay.act(step)
            }
        }
        return { sink.yield($0) }
    }

    func update(_ phase: AgentSession.Phase, drive: Bool, visual: Bool) {
        ring.show(phase)
        switch phase {
        case .thinking, .acting:
            // A drawing turn is an answer in the chat, not work on the screen.
            if !visual { overlay.begin(drive ? .drive : .background) }
        case .confirming: overlay.waiting()
        case .finished: overlay.end(.done)
        case .failed, .stopped: overlay.end(.stopped)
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
