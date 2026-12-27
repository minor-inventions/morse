import ApplicationServices

extension ScreenReader {
    /// The menu a pop-up button has open, or nil when it's closed.
    package static func openMenu(of button: AXUIElement) -> AXUIElement? {
        children(button).first { string($0, kAXRoleAttribute) == kAXMenuRole }
    }

    /// A menu's items by name, but the ones it shows as unavailable. Chrome names one by its value. Nothing is
    /// read of anything else in it, which could be a password field. A menu too long to read whole gives none:
    /// a name could be in it twice.
    package static func options(of menu: AXUIElement) -> [(item: AXUIElement, name: String)] {
        let items = children(menu)
        guard items.count <= 1000 else { return [] }
        return items.compactMap { item in
            guard let (role, secure) = kind(of: item), !secure, role == kAXMenuItemRole else { return nil }
            let names = [kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute]
            guard let name = names.lazy.compactMap({ string(item, $0) }).first(where: { !$0.isEmpty }) else {
                return nil
            }
            var enabled: CFTypeRef?
            AXUIElementCopyAttributeValue(item, kAXEnabledAttribute as CFString, &enabled)
            return enabled as? Bool == false ? nil : (item, name)
        }
    }

    private static func children(_ element: AXUIElement) -> [AXUIElement] {
        var children: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &children)
        return children as? [AXUIElement] ?? []
    }
}
