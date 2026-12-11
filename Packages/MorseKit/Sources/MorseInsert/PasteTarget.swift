import MorseCore

/// The process at key-down and the privacy checks for this take. A matching
/// process cannot establish that the same window or field still has focus.
public struct PasteTarget: Sendable {
    public enum Decision: Equatable, Sendable {
        case paste(Int32, concealed: Bool)
        case copy(Problem)
        case discard(Problem)
    }

    private let pid: Int32?
    private let secret: Bool

    public init(pid: Int32?, secureInput: Bool, passwordField: Bool) {
        self.pid = pid
        secret = secureInput || passwordField
    }

    public func decision(frontPID: Int32?, allowed: Bool) -> Decision {
        guard allowed else { return secret ? .discard(.privatePasteNotAllowed) : .copy(.pasteNotAllowed) }
        guard let pid, pid > 0, let frontPID, frontPID > 0 else {
            return secret ? .discard(.privatePasteStopped) : .copy(.pasteAppUnknown)
        }
        guard pid == frontPID else { return secret ? .discard(.privatePasteStopped) : .copy(.pasteAppChanged) }
        return .paste(pid, concealed: secret)
    }
}
