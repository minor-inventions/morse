import ApplicationServices
import MorseContext

/// The system calls `AccessibilityControls` makes on a control. A test stands in for the app
/// behind them.
struct AccessibilityCalls: Sendable {
    var frame: @Sendable (AXUIElement) -> CGRect? = { ScreenReader.frame(of: $0) }
    var label: @Sendable (AXUIElement) -> String? = { AppControls.label(of: $0) }
    var kind: @Sendable (AXUIElement) -> (role: String, secure: Bool)? = { ScreenReader.kind(of: $0) }
    var focused: @Sendable (AXUIElement) -> Bool = {
        ScreenReader.Attributes($0, [kAXFocusedAttribute])?.focused == true
    }
    /// Nil when the control doesn't answer.
    var value: @Sendable (AXUIElement, String) -> CFTypeRef? = { element, attribute in
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
        return value
    }
    var set: @Sendable (AXUIElement, String, CFTypeRef) -> AXError = {
        AXUIElementSetAttributeValue($0, $1 as CFString, $2)
    }
    var perform: @Sendable (AXUIElement, String) -> AXError = { AXUIElementPerformAction($0, $1 as CFString) }
}
