import MorseContext
import MorseText
import MorseTextCore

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
        app: FrontApp? = nil, fieldChanged: Bool = false
    ) {
        self.pid = pid
        secret = secureInput || passwordField || focus == .password
        noField = fieldChanged || Self.hasNoField(focus, app: app)
    }

    /// Unrecognized roles and failed reads are inconclusive. A terminal or
    /// custom editor may accept paste even without exposing a text field.
    private static func hasNoField(_ focus: FocusedField.Focus, app: FrontApp?) -> Bool {
        let t3 = app?.bundleID == "com.t3tools.t3code"
        var customEditor: Bool { Place.code.contains(Place(app)) }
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

    /// Decided in Core (land.blood), for Omarchy too.
    public func decision(frontPID: Int32?, allowed: Bool) -> Decision {
        let code = morse_text_place(allowed ? 1 : 0, secret ? 1 : 0, noField ? 1 : 0, pid ?? 0, frontPID ?? 0)
        switch (code & 15, code >> 4) {
        case (1, _): return .paste(pid ?? 0, concealed: secret)
        case (2, 1): return .copy(.pasteNotAllowed)
        case (2, 2): return .copy(.pasteAppChanged)
        case (2, 4): return .copyForLater
        case (2, _): return .copy(.pasteAppUnknown)
        case (_, 1): return .discard(.privatePasteNotAllowed)
        default: return .discard(.privatePasteStopped)
        }
    }
}
