import CoreGraphics
import Testing

@testable import MorseContext

@Suite struct ScreenReaderHitTests {
    /// The hit named from the element under the point (first) up through its parents.
    private func hit(_ chain: [(role: String, name: String?)]) -> ScreenReader.Hit {
        var naming = ScreenReader.Naming(role: chain[0].role, name: chain[0].name, window: "Mail", pid: 42)
        for element in chain.dropFirst() where !naming.done { naming.parent(role: element.role, name: element.name) }
        return naming.hit
    }

    @Test("Text inside a button names the button: that's what the click presses")
    func button() {
        let send = hit([("AXStaticText", "Send"), ("AXButton", "Send"), ("AXGroup", "Actions")])
        #expect(send == ScreenReader.Hit(role: "AXButton", label: "Send", window: "Mail", pid: 42))
        let icon = hit([("AXImage", nil), ("AXButton", "Delete")])
        #expect(icon.role == "AXButton" && icon.label == "Delete" && icon.own)
    }

    @Test("When Chrome's page tree collapses, the only name under the point is the page's: not the hit's own")
    func collapsed() {
        let page = hit([("AXWebArea", "Draft: thanks")])
        #expect(page.label == "Draft: thanks" && !page.own)
        let inside = hit([("AXGroup", nil), ("AXGroup", nil), ("AXWebArea", "Draft: thanks")])
        #expect(inside.role == "AXGroup" && inside.label == "Draft: thanks" && !inside.own)
        let window = hit([("AXScrollArea", nil), ("AXWindow", "Mail")])
        #expect(!window.own)
        // A button without a name of its own keeps the page's, still not its own.
        let unnamed = hit([("AXWebArea", "Draft: thanks"), ("AXButton", nil)])
        #expect(unnamed.role == "AXButton" && !unnamed.own)
    }

    @Test("A group named for what it does is still read by the rules, but isn't the hit's own name")
    func group() {
        let send = hit([("AXGroup", "Send")])
        #expect(send.label == "Send" && !send.own)
        let text = hit([("AXStaticText", "Hi Sam"), ("AXGroup", "Message")])
        #expect(text.label == "Hi Sam" && text.own)
    }

    /// A stand-in Accessibility tree: each element's role, frame and children.
    private final class Element {
        let role: String
        let frame: CGRect
        let children: [Element]
        init(_ role: String, _ frame: CGRect, _ children: [Element] = []) {
            (self.role, self.frame, self.children) = (role, frame, children)
        }
    }

    private func deepest(at point: CGPoint, from start: Element) -> Element {
        ScreenReader.deepest(at: point, from: start, role: \.role, children: \.children, frame: \.frame)
    }

    @Test("Chrome's stale answer (the page's main group) is walked down to the button under the point")
    func staleAnswer() {
        let label = Element("AXStaticText", CGRect(x: 520, y: 500, width: 40, height: 16))
        let send = Element("AXButton", CGRect(x: 507, y: 492, width: 65, height: 32), [label])
        let body = Element("AXTextArea", CGRect(x: 507, y: 380, width: 900, height: 100))
        let compose = Element("AXGroup", CGRect(x: 475, y: 370, width: 1000, height: 170), [body, send])
        let main = Element("AXGroup", CGRect(x: 475, y: 114, width: 1037, height: 868), [compose])
        // The button, not its label: a button is never walked into.
        #expect(deepest(at: CGPoint(x: 539, y: 508), from: main) === send)
        // A blank spot stays the group: nothing named is under it.
        #expect(deepest(at: CGPoint(x: 1300, y: 240), from: main) === main)
        // A fresh answer that is already the button stays it.
        #expect(deepest(at: CGPoint(x: 539, y: 508), from: send) === send)
    }

    @Test("A secure field or an element that doesn't answer is never walked into")
    func neverInto() {
        let button = Element("AXButton", CGRect(x: 10, y: 10, width: 20, height: 20))
        let field = Element("AXGroup", CGRect(x: 0, y: 0, width: 100, height: 100), [button])
        let found = ScreenReader.deepest(
            at: CGPoint(x: 15, y: 15), from: field, role: { _ in nil }, children: \.children, frame: \.frame)
        #expect(found === field)
    }
}
