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

    /// The front app's process, or nil for one that takes no paste. macOS names loginwindow as
    /// the front app when no app is active, such as just after unlocking or when a window shows
    /// in front without its app being activated: a ⌘V sent there lands nowhere.
    public static func frontPID(_ pid: Int32?, bundleID: String?) -> Int32? {
        bundleID == "com.apple.loginwindow" ? nil : pid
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
