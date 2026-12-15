import AppKit
import Carbon
import MorseContext
import MorseInsert

/// Every synthetic event is sent to the approved process and marked so physical
/// input can cancel a task independently. No global paste or clipboard writes.
@MainActor
enum ControlInput {
    nonisolated static let marker: Int64 = 0x4D4F525345

    static func focus(_ node: AXUIElement, target: ControlTarget) throws -> ControlReceipt {
        guard !ControlNodes.secure(node),
            AXUIElementSetAttributeValue(node, kAXFocusedAttribute as CFString, kCFBooleanTrue) == .success
        else { throw ControlIssue.driver }
        let focused = ControlNodes.value(node, kAXFocusedAttribute) as? Bool == true
        return ControlReceipt(focused ? "Focused \(target.name)" : "Check the text field", verified: focused)
    }

    nonisolated static func selection(_ node: AXUIElement) -> NSRange? {
        guard let object = ControlNodes.value(node, kAXSelectedTextRangeAttribute),
            CFGetTypeID(object) == AXValueGetTypeID()
        else { return nil }
        var range = CFRange()
        guard AXValueGetValue(object as! AXValue, .cfRange, &range), range.location >= 0, range.length >= 0,
            range.location < Int.max - 4000
        else { return nil }
        return NSRange(location: range.location, length: range.length)
    }

    static func insertionPoint(in node: AXUIElement, target: ControlTarget, pid: Int32) -> NSRange? {
        guard target.role == .field, target.enabled, target.focused, !ControlNodes.secure(node),
            let before = selection(node), before == target.selection,
            let focused = ScreenReader.element(AXUIElementCreateApplication(pid), kAXFocusedUIElementAttribute),
            CFEqual(node, focused)
        else { return nil }
        return before
    }

    static func insertionConfirmed(_ node: AXUIElement, from before: NSRange, text: String) -> Bool {
        !ControlNodes.secure(node)
            && selection(node) == NSRange(location: before.location + text.utf16.count, length: 0)
    }

    static func type(_ text: String, in node: AXUIElement, target: ControlTarget, pid: Int32) async throws
        -> ControlReceipt
    {
        guard !text.isEmpty, text.utf8.count <= 4000, ControlPolicy.printable(text),
            let before = insertionPoint(in: node, target: target, pid: pid)
        else { throw ControlIssue.changed }
        let result = AXUIElementSetAttributeValue(node, kAXSelectedTextAttribute as CFString, text as CFString)
        // A slow app can accept the write after the Accessibility deadline.
        // Read back the cursor once. Never deliver a second copy.
        if result == .cannotComplete {
            try await Task.sleep(for: .milliseconds(140))
        } else if result != .success {
            throw ControlIssue.driver
        }
        let moved = insertionConfirmed(node, from: before, text: text)
        return ControlReceipt(moved ? "Text inserted" : "Check the text field", verified: moved)
    }

    private static func chord(_ key: ControlKey) throws -> (CGKeyCode, CGEventFlags) {
        let letter: Character
        switch key {
        case .arrowUp: return (CGKeyCode(kVK_UpArrow), [])
        case .arrowDown: return (CGKeyCode(kVK_DownArrow), [])
        case .arrowLeft: return (CGKeyCode(kVK_LeftArrow), [])
        case .arrowRight: return (CGKeyCode(kVK_RightArrow), [])
        case .pageUp: return (CGKeyCode(kVK_PageUp), [])
        case .pageDown: return (CGKeyCode(kVK_PageDown), [])
        case .tab: return (CGKeyCode(kVK_Tab), [])
        case .nextTab: return (CGKeyCode(kVK_Tab), .maskControl)
        case .previousTab: return (CGKeyCode(kVK_Tab), [.maskControl, .maskShift])
        case .newTab: letter = "t"
        case .newWindow: letter = "n"
        case .find: letter = "f"
        case .back: letter = "["
        case .forward: letter = "]"
        case .undo, .redo: letter = "z"
        case .zoomIn: letter = "="
        case .zoomOut: letter = "-"
        case .selectAll: letter = "a"
        }
        guard let code = PasteKey.lookUp(letter) else { throw ControlIssue.unsupported }
        return (code, key == .redo ? [.maskCommand, .maskShift] : .maskCommand)
    }

    static func key(_ key: ControlKey, pid: Int32, app: String) throws -> ControlReceipt {
        let (code, flags) = try chord(key)
        let source = CGEventSource(stateID: .privateState)
        guard let down = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: true),
            let up = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: false)
        else { throw ControlIssue.driver }
        for event in [down, up] {
            event.flags = flags
            event.setIntegerValueField(.eventSourceUserData, value: marker)
            event.postToPid(pid)
        }
        return ControlReceipt("Sent \(key.rawValue) to \(app)", verified: false)
    }

    static func scroll(_ direction: ControlDirection, pid: Int32, frame: CGRect) throws -> ControlReceipt {
        let distance = Int32(min(680, max(80, frame.height * 0.65)))
        let vertical: Int32 = direction == .up ? distance : direction == .down ? -distance : 0
        let horizontal: Int32 = direction == .left ? distance : direction == .right ? -distance : 0
        guard
            let event = CGEvent(
                scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: vertical,
                wheel2: horizontal, wheel3: 0)
        else { throw ControlIssue.driver }
        event.location = CGPoint(x: frame.midX, y: frame.midY)
        event.flags = []
        event.setIntegerValueField(.eventSourceUserData, value: marker)
        event.postToPid(pid)
        return ControlReceipt("Sent scroll \(direction.rawValue)", verified: false)
    }
}

extension MacControlDesktop {
    public nonisolated static func issued(_ event: CGEvent) -> Bool {
        event.getIntegerValueField(.eventSourceUserData) == ControlInput.marker
    }
}
