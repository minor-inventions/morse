// Independent of Morse's browser observer. The first tab belongs to the suite.
// Each subsequent tab reports visibility under its own server-side fixture ID.
import AppKit

enum TabCheck {
    static func selected(marker: Bool, visibility: [Bool?]) -> Int? {
        guard !visibility.isEmpty, visibility.allSatisfy({ $0 != nil }) else { return nil }
        let visible = ([marker] + visibility.map { $0 == true }).enumerated().filter { $0.element }
        return visible.count == 1 ? visible[0].offset + 1 : nil
    }

    static func selected(_ task: Suite.Task, server: PageServer, run: String) -> Int? {
        guard let browserWindow,
            NSWorkspace.shared.frontmostApplication?.processIdentifier == browserWindow.pid
        else { return nil }
        let ids = [run] + task.tabs.indices.map { "\(run)-\($0)" }
        return selected(
            marker: browserWindow.title.contains(browserWindow.marker),
            visibility: ids.map { server.report($0)?.visible })
    }

    // Only inspect the fixture browser's focused control, never its value.
    static func findFocused() -> Bool {
        guard let browserWindow else { return false }
        func read(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
            var value: CFTypeRef?
            guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
            return value
        }
        let app = AXUIElementCreateApplication(browserWindow.pid)
        guard let focus = read(app, kAXFocusedUIElementAttribute),
            CFGetTypeID(focus) == AXUIElementGetTypeID()
        else { return false }
        let field = focus as! AXUIElement
        guard read(field, kAXRoleAttribute) as? String == kAXTextFieldRole,
            let window = read(field, kAXWindowAttribute), CFEqual(window, browserWindow.window)
        else { return false }
        return [kAXTitleAttribute, kAXDescriptionAttribute, kAXPlaceholderValueAttribute].contains { key in
            guard let label = read(field, key) as? String else { return false }
            return label.lowercased().split(separator: " ").first == "find"
        }
    }
}
