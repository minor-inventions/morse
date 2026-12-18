/// Decide on the first key-down. Neither a repeat nor the release can start a
/// second session, even if the first one failed or was stopped from the pill.
public struct AssistantShortcut: Sendable {
    public enum Action: Equatable, Sendable { case press, release, startLive, endLive }

    private var pressed: Action?

    public init() {}

    public mutating func handle(down: Bool, liveEnabled: Bool, liveActive: Bool) -> Action? {
        guard down else {
            defer { pressed = nil }
            return pressed == .press ? .release : nil
        }
        // PushToTalk handles its own repeats and can recover after a lost key-up.
        if pressed == .press, !liveEnabled, !liveActive { return .press }
        guard pressed == nil else { return nil }
        if liveActive {
            pressed = .endLive
        } else {
            pressed = liveEnabled ? .startLive : .press
        }
        return pressed
    }

    /// Live leaves Esc with the front app, even during a delegated task.
    public static func catchesEscape(liveActive: Bool, taking: Bool, running: Bool, speaking: Bool) -> Bool {
        !liveActive && (taking || running || speaking)
    }
}
