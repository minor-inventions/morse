import CoreGraphics
import MorseContext

/// Feedback describes a mouse event after Drive has posted it. No observer
/// of the user's input is needed. A release knows whether it ended a drag.
public struct DriveFeedback: Sendable {
    public let posted = ContinuousClock.now
    public enum Kind: Equatable, Sendable { case tap, drag, drop }
    public let kind: Kind
    public let point: CGPoint

    init?(_ event: CGEvent, dropping: Bool) {
        guard event.getIntegerValueField(.eventSourceUserData) == morseInputTag else { return nil }
        switch event.type {
        case .leftMouseDragged: kind = .drag
        case .leftMouseUp: kind = dropping ? .drop : .tap
        default: return nil
        }
        point = event.location
    }

    /// Re-check the run after each potentially slow password check. Successful
    /// completion can follow a click in the same turn, before its first frame.
    @MainActor
    static func consume(
        _ stream: AsyncStream<Self>, session: AgentSession,
        now: () -> ContinuousClock.Instant = { .now },
        allowed: @MainActor () async -> Bool, draw: @MainActor (Self?) -> Void
    ) async {
        for await sample in stream {
            guard !Task.isCancelled else { return }
            let safe = await allowed()
            guard !Task.isCancelled else { return }
            guard safe, !session.escapeArmed, sample.posted.duration(to: now()) < .milliseconds(200) else {
                draw(nil)
                continue
            }
            switch session.phase {
            case .thinking, .acting, .finished: draw(sample)
            default: draw(nil)
            }
        }
    }

    @MainActor
    public static func listen(
        _ stream: AsyncStream<Self>, session: AgentSession, draw: @MainActor (Self?) -> Void
    ) async {
        await consume(
            stream, session: session,
            allowed: {
                guard let pid = FrontApp.current()?.pid else { return false }
                let password = await Task.detached { FocusedField.isPassword(in: pid) }.value
                let front = FrontApp.current()
                return front?.pid == pid && !MacObserver.isPrivate(front, passwordField: { _ in password })
            }, draw: draw)
    }
}
