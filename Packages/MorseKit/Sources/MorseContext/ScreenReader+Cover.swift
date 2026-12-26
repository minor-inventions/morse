import ApplicationServices

extension ScreenReader {
    /// Whether a click at `point` would press something other than `element`: another control, or another
    /// window of the same app, lying over it. A page or group there doesn't count: Chrome can answer with
    /// what's around the point. False when nothing answers.
    package static func covered(_ element: AXUIElement, at point: CGPoint, pid: Int32) -> Bool {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.05)
        var found: AXUIElement?
        guard AXUIElementCopyElementAtPosition(app, Float(point.x), Float(point.y), &found) == .success, let found
        else { return false }
        if let its = self.element(found, kAXWindowAttribute), let own = self.element(element, kAXWindowAttribute),
            !CFEqual(its, own)
        {
            return true
        }
        return covers(line(from: found), line(from: element), same: CFEqual) {
            string($0, kAXRoleAttribute).map(pressable.contains) ?? false
        }
    }

    /// Whether what's `under` the point, from the innermost out, is part of a control that neither is
    /// `own`'s first, nor holds it, nor is inside it.
    static func covers<Node>(
        _ under: [Node], _ own: [Node], same: (Node, Node) -> Bool, presses: (Node) -> Bool
    ) -> Bool {
        guard let control = own.first, !under.contains(where: { same($0, control) }),
            let over = under.first(where: presses)
        else { return false }
        return !own.contains { same($0, over) }
    }

    /// An element and what it's in, a few levels up.
    private static func line(from element: AXUIElement) -> [AXUIElement] {
        var line = [element]
        while line.count < 8, let last = line.last, let parent = self.element(last, kAXParentAttribute) {
            AXUIElementSetMessagingTimeout(parent, 0.05)
            line.append(parent)
        }
        return line
    }
}
