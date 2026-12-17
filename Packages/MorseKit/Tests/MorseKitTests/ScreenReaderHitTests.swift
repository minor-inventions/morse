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

    @Test("Chrome's stale answer for the Send button (the page's main group) clears nothing")
    func staleAnswer() {
        // What the probe got at Send's centre after a query on a blank spot of the page.
        let stale = hit([("AXGroup", nil), ("AXWebArea", "Draft: — Test Mail"), ("AXScrollArea", nil)])
        #expect(stale.label == "Draft: — Test Mail" && !stale.own)
    }

    @Test("A list's, a table's or a row's name is where a click is, not what it presses")
    func structural() {
        #expect(!hit([("AXList", "Mail")]).own)
        #expect(!hit([("AXTable", "Messages")]).own)
        // A stale answer can be a row with a Delete button in it.
        #expect(!hit([("AXRow", "Lunch on Friday")]).own)
        #expect(hit([("AXStaticText", "Delete"), ("AXButton", "Delete"), ("AXRow", "Lunch on Friday")]).own)
    }
}
