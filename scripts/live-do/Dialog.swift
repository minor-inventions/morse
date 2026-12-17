// A system dialog (macOS asking about a permission or a password) sits over the page a run
// acts on, so every run behind it fails for a reason that isn't Morse's. The suite stops on
// one that stays up and says which process shows it and its buttons; someone answers it,
// then runs the suite again. Best effort, through Accessibility, which live-do needs anyway.
import AppKit

enum SystemDialog {
    /// The processes macOS shows its own prompts from.
    static let owners: Set<String> = [
        "com.apple.UserNotificationCenter", "com.apple.SecurityAgent", "com.apple.coreservices.uiagent",
        "com.apple.accessibility.universalAccessAuthWarn",
    ]

    /// A dialog that's still up after `patience`, as its process and buttons, or nil: a window
    /// that goes by itself (an app being verified) isn't one to stop for.
    static func lasting(patience: TimeInterval = 5) -> String? {
        let deadline = Date(timeIntervalSinceNow: patience)
        while let shown = showing() {
            guard Date() < deadline else { return shown }
            sleep(ms: 500)
        }
        return nil
    }

    /// The first dialog up now: its process's name and its buttons, never its text, which can
    /// name a file or a Keychain item.
    static func showing() -> String? {
        // The list of running apps is brought up to date only by the main run loop.
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
        for app in NSWorkspace.shared.runningApplications where owners.contains(app.bundleIdentifier ?? "") {
            let element = AXUIElementCreateApplication(app.processIdentifier)
            var windows: CFTypeRef?
            guard AXUIElementCopyAttributeValue(element, kAXWindowsAttribute as CFString, &windows) == .success,
                let window = (windows as? [AXUIElement])?.first
            else { continue }
            var buttons: [String] = []
            collect(window, into: &buttons, depth: 0)
            let name = app.localizedName ?? app.bundleIdentifier ?? "a system process"
            return buttons.isEmpty ? name : "\(name), buttons \(buttons.joined(separator: " / "))"
        }
        return nil
    }

    /// The dialog's button titles, a few levels down.
    private static func collect(_ element: AXUIElement, into buttons: inout [String], depth: Int) {
        guard depth < 5, buttons.count < 4 else { return }
        var role: CFTypeRef?
        var title: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &role)
        if role as? String == kAXButtonRole,
            AXUIElementCopyAttributeValue(element, kAXTitleAttribute as CFString, &title) == .success,
            let text = title as? String, !text.isEmpty
        {
            buttons.append(text)
        }
        var children: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &children) == .success,
            let list = children as? [AXUIElement]
        else { return }
        for child in list { collect(child, into: &buttons, depth: depth + 1) }
    }
}
