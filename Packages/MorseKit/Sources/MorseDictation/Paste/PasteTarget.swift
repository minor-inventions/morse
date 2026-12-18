import MorseContext
import MorseSpeech

/// The process at key-down and the privacy checks for this take. A matching
/// process cannot establish that the same window or field still has focus.
public struct PasteTarget: Sendable {
    public enum Decision: Equatable, Sendable {
        case paste(Int32, concealed: Bool)
        case copyForLater
        case copyFailed
        case copy(Problem)
        case discard(Problem)
    }

    private let pid: Int32?
    private let secret: Bool
    private let noField: Bool

    public init(
        pid: Int32?, secureInput: Bool, passwordField: Bool, focus: FocusedField.Focus = .unknown,
        app: FrontApp? = nil
    ) {
        self.pid = pid
        secret = secureInput || passwordField || focus == .password
        noField = Self.hasNoField(focus, app: app)
    }

    /// Unrecognized roles and failed reads are inconclusive. A terminal or
    /// custom editor may accept paste even without exposing a text field.
    private static func hasNoField(_ focus: FocusedField.Focus, app: FrontApp?) -> Bool {
        // T3 Code's composer can surface as the surrounding web view. Scope
        // this exception to delivery so it doesn't enable project lookup or code rules.
        let t3 = app?.bundleID == "com.t3tools.t3code"
        var customEditor: Bool { t3 || Place.code.contains(Place(app)) }
        switch focus {
        case .unknown, .password: return false
        case .missing: return !customEditor
        case .role(let role):
            switch role {
            case "AXButton", "AXCheckBox", "AXRadioButton", "AXPopUpButton", "AXMenuItem", "AXLink",
                "AXSlider", "AXToolbar", "AXTab", "AXSwitch", "AXImage", "AXIcon":
                return true
            case "AXStaticText": return !t3
            case "AXWindow", "AXApplication", "AXWebArea", "AXList", "AXOutline", "AXTable", "AXRow",
                "AXScrollArea", "AXBrowser":
                return !customEditor
            case "AXGroup", "AXUnknown": return app?.bundleID == "com.apple.finder"
            default: return false
            }
        }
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
        if noField { return secret ? .discard(.privatePasteStopped) : .copyForLater }
        return .paste(pid, concealed: secret)
    }
}
