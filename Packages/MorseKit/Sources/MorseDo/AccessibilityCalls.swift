import ApplicationServices
import MorseContext
import MorseCore

/// Whether an app got a write, as far as its answer says. From AXError.h, and the results
/// AXUIElement.h lists for `AXUIElementPerformAction` and `AXUIElementSetAttributeValue`
/// (macOS 27.3 SDK).
enum Delivery {
    case delivered
    /// Turned down: the app won't act on it.
    case refused
    /// It may have been carried out, or still be. Only a read that shows its effect settles it:
    /// never send it again, or anything in its place.
    case uncertain

    init(_ answer: AXError) {
        switch answer {
        case .success: self = .delivered
        // The control, action, attribute or value isn't one the app takes, or Morse may not ask.
        case .illegalArgument, .invalidUIElement, .attributeUnsupported, .actionUnsupported, .notImplemented,
            .apiDisabled:
            self = .refused
        // `cannotComplete` is a timeout too: an app running a sheet inside its press handler
        // answers late, which "does not necessarily mean that the function has failed". `failure`
        // is any system error, before or after the app acted. No other code is listed for a write.
        default: self = .uncertain
        }
    }
}

/// The system calls `AccessibilityControls` makes on a control. A test stands in for the app
/// behind them.
struct AccessibilityCalls: Sendable {
    var frame: @Sendable (AXUIElement) -> CGRect? = { ScreenReader.frame(of: $0) }
    var label: @Sendable (AXUIElement) -> String? = { AppControls.label(of: $0) }
    var kind: @Sendable (AXUIElement) -> (role: String, secure: Bool)? = { ScreenReader.kind(of: $0) }
    /// Nil when the control doesn't answer.
    var focusedElement: @Sendable (Int32) -> AXUIElement? = { pid in
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.25)
        return ScreenReader.element(app, kAXFocusedUIElementAttribute)
    }
    var focused: @Sendable (AXUIElement) -> Bool? = { ScreenReader.Attributes($0, [kAXFocusedAttribute])?.focused }
    /// Nil when the control doesn't answer.
    var value: @Sendable (AXUIElement, String) -> CFTypeRef? = { element, attribute in
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
        return value
    }
    var set: @Sendable (AXUIElement, String, CFTypeRef) -> AXError = {
        AXUIElementSetAttributeValue($0, $1 as CFString, $2)
    }
    /// Whether the control offers the action; nil when it doesn't answer.
    var offers: @Sendable (AXUIElement, String) -> Bool? = { element, action in
        var names: CFArray?
        guard AXUIElementCopyActionNames(element, &names) == .success else { return nil }
        return (names as? [String])?.contains(action)
    }
    /// Whether a click at the point, in the app with this pid, would press something else.
    var isOnTop: @Sendable (AXUIElement, CGPoint) async throws -> Bool = { try await ScreenReader.isOnTop($0, at: $1) }
    var covered: @Sendable (AXUIElement, CGPoint, Int32) -> Bool = { ScreenReader.covered($0, at: $1, pid: $2) }
    var menu: @Sendable (AXUIElement) -> AXUIElement? = { ScreenReader.openMenu(of: $0) }
    var options: @Sendable (AXUIElement) -> [(item: AXUIElement, name: String)] = { ScreenReader.options(of: $0) }
    var isWeb: @Sendable (AXUIElement) -> Bool = { ScreenReader.isWeb($0) }
    /// Asks the control's app to describe itself in full.
    var describe: @Sendable (AXUIElement) -> Void = { ScreenReader.describeFully($0) }
    var perform: @Sendable (AXUIElement, String) -> AXError = { AXUIElementPerformAction($0, $1 as CFString) }
    /// Paces the reads that look for an uncertain write.
    var clock: any Sleeper = RealSleeper()
}
