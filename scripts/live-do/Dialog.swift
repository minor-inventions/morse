// A system dialog (macOS asking about a permission or a password) sits over the page a run
// acts on, so every run behind it fails for a reason that isn't Morse's. The suite stops
// on one and says so; someone answers it, then runs the suite again. Read through
// Accessibility, which live-do needs anyway.
import AppKit

enum SystemDialog {
    /// The processes macOS shows its own prompts from.
    static let owners: Set<String> = [
        "com.apple.UserNotificationCenter", "com.apple.SecurityAgent", "com.apple.coreservices.uiagent",
        "com.apple.accessibility.universalAccessAuthWarn",
    ]

    /// What the first dialog that's up says, or nil when none is.
    static func showing() -> String? {
        for app in NSWorkspace.shared.runningApplications where owners.contains(app.bundleIdentifier ?? "") {
            let element = AXUIElementCreateApplication(app.processIdentifier)
            var windows: CFTypeRef?
            guard AXUIElementCopyAttributeValue(element, kAXWindowsAttribute as CFString, &windows) == .success,
                let window = (windows as? [AXUIElement])?.first
            else { continue }
            var texts: [String] = []
            collect(window, into: &texts, depth: 0)
            let said = texts.joined(separator: " ").prefix(200)
            return said.isEmpty ? app.localizedName ?? "a system dialog" : String(said)
        }
        return nil
    }

    /// The dialog's static text, a few levels down.
    private static func collect(_ element: AXUIElement, into texts: inout [String], depth: Int) {
        guard depth < 5, texts.count < 4 else { return }
        var role: CFTypeRef?
        var value: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &role)
        if role as? String == kAXStaticTextRole,
            AXUIElementCopyAttributeValue(element, kAXValueAttribute as CFString, &value) == .success,
            let text = value as? String, !text.isEmpty
        {
            texts.append(text)
        }
        var children: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &children) == .success,
            let list = children as? [AXUIElement]
        else { return }
        for child in list { collect(child, into: &texts, depth: depth + 1) }
    }
}
