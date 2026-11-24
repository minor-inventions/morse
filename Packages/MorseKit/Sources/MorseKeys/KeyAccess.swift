/// Whether a lone-modifier dictation key can be heard. It needs Accessibility, and without
/// it macOS drops the presses with no sign, so the user has to be told. Checked often, but
/// it only speaks when the answer changes, so dismissing the problem sticks.
public struct KeyAccess: Sendable {
    public enum Change: Equatable, Sendable {
        /// The key can't be heard: say so.
        case lost
        /// It can be heard again (allowed, or no lone key any more): the problem can go.
        case granted
    }

    private var heard: Bool?

    public init() {}

    /// `needed`: a lone key is in use. `allowed`: Morse has Accessibility.
    public mutating func check(needed: Bool, allowed: Bool) -> Change? {
        let now = !needed || allowed
        defer { heard = now }
        if now == heard { return nil }
        if now { return heard == nil ? nil : .granted }
        return .lost
    }

    /// The keys changed: check them afresh, so a new lone key is named even if the last
    /// one was already reported.
    public mutating func reset() { heard = nil }
}
