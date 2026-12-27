import ApplicationServices

extension ScreenReader {
    /// The menu a pop-up button has open, or nil when it's closed.
    package static func openMenu(of button: AXUIElement) -> AXUIElement? {
        children(button).first { string($0, kAXRoleAttribute) == kAXMenuRole }
    }

    /// A menu's items by name, but the ones it shows as unavailable. Chrome names one by its value. Nothing is
    /// read of anything else in it, which could be a password field. A menu that couldn't be read whole gives none:
    /// a name could be in it twice.
    package static func options(of menu: AXUIElement) -> [(item: AXUIElement, name: String)] {
        let items = children(menu)
        guard items.count <= 1000 else { return [] }
        var whole = true
        func read(_ item: AXUIElement, _ attribute: String) -> CFTypeRef? {
            var value: CFTypeRef?
            // A line between items has no name, but one that didn't answer may have.
            switch AXUIElementCopyAttributeValue(item, attribute as CFString, &value) {
            case .success, .noValue, .attributeUnsupported: break
            default: whole = false
            }
            return value
        }
        var options: [(item: AXUIElement, name: String)] = []
        for item in items {
            guard let (role, secure) = kind(of: item) else { return [] }
            guard !secure, role == kAXMenuItemRole, read(item, kAXEnabledAttribute) as? Bool != false else { continue }
            let names = [kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute]
            let name = names.lazy.compactMap { read(item, $0) as? String }.first { !$0.isEmpty }
            guard whole else { return [] }
            if let name { options.append((item, name)) }
        }
        return options
    }

    private static func children(_ element: AXUIElement) -> [AXUIElement] {
        var children: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &children)
        return children as? [AXUIElement] ?? []
    }
}
