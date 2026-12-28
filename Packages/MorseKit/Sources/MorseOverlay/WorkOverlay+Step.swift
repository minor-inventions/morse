import AppKit

extension WorkOverlay {
    public enum Mode: Sendable { case background, drive }
    public enum Ending: Sendable {
        /// One blink, then it fades.
        case done
        /// It fades where it was.
        case stopped
    }

    /// One step, in Accessibility's global points (top-left origin).
    public struct Step: Sendable, Equatable {
        public enum Kind: Sendable, Equatable { case point, click, type, scroll, wait }
        public var kind: Kind
        public var point: CGPoint?
        public var control: CGRect?
        /// Where the caret is, for typing.
        public var caret: CGRect?
        public var pid: Int32?
        public var window: CGRect?
        public var secrets: [CGRect]
        public var others: [CGRect]
        /// The field with focus is a password field: no cursor at all.
        public var password: Bool

        public init(
            _ kind: Kind, point: CGPoint? = nil, control: CGRect? = nil, caret: CGRect? = nil, pid: Int32? = nil,
            window: CGRect? = nil, secrets: [CGRect] = [], others: [CGRect] = [], password: Bool = false
        ) {
            self.kind = kind
            self.point = point
            self.control = control
            self.caret = caret
            self.pid = pid
            self.window = window
            self.secrets = secrets
            self.others = others
            self.password = password
        }
    }
}
