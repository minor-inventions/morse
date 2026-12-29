import ApplicationServices
import Foundation

/// What the front window of a code editor says about where it is: the file it shows
/// (Accessibility's `AXDocument`, which VS Code, Cursor and Xcode set) and its title.
/// Read once, on key down, used to find the project folder, then dropped.
public struct EditorWindow: Sendable, Equatable {
    public var document: URL?
    public var title: String?

    public init(document: URL?, title: String?) {
        self.document = document
        self.title = title
    }

    /// The focused window of `app`, through Accessibility, which Morse already has for
    /// pasting. Nil without Accessibility, without a window, or if the app doesn't answer
    /// within 50 ms per question.
    @Sendable public static func read(_ app: FrontApp) -> EditorWindow? {
        guard let pid = app.pid else { return nil }
        let element = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(element, 0.05)
        var focused: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXFocusedWindowAttribute as CFString, &focused) == .success,
            let focused, CFGetTypeID(focused) == AXUIElementGetTypeID()
        else { return nil }
        let window = focused as! AXUIElement  // Checked by type ID above.
        AXUIElementSetMessagingTimeout(window, 0.05)
        func string(_ attribute: String) -> String? {
            var value: CFTypeRef?
            guard AXUIElementCopyAttributeValue(window, attribute as CFString, &value) == .success else { return nil }
            return value as? String
        }
        let document = string(kAXDocumentAttribute).flatMap(URL.init(string:)).flatMap { $0.isFileURL ? $0 : nil }
        return EditorWindow(document: document, title: string(kAXTitleAttribute))
    }
}
