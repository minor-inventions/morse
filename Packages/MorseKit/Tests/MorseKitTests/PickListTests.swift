import Testing

@testable import MorseShell

@Suite("Pick list: the paper sheet's choices, search and keyboard")
struct PickListTests {
    static let apps = [
        "All apps", "T3 Code (Beta)", "Morse", "Claude", "ChatGPT", "Ghostty", "Slack", "Mail", "Xcode", "Safari",
    ].map { PickList.Row.choice(id: $0, name: $0) }

    @Test("Search shows only above seven choices")
    func searchThreshold() {
        #expect(PickList(rows: Self.apps, current: "All apps").showsSearch)
        let short = Self.apps.prefix(7)
        #expect(!PickList(rows: Array(short), current: "All apps").showsSearch)
        let withActions = Array(short) + [.action(id: "record", name: "Record shortcut…")]
        #expect(!PickList(rows: withActions, current: nil).showsSearch)
    }

    @Test("Opens on the current choice, in the original order")
    func opensOnCurrent() {
        let list = PickList(rows: Self.apps, current: "Claude")
        #expect(list.highlighted == "Claude")
        #expect(list.visible.map(\.id) == Self.apps.map(\.id))
    }

    @Test("Without a current choice it opens on the first row")
    func opensOnFirst() {
        #expect(PickList(rows: Self.apps, current: nil).highlighted == "All apps")
    }

    @Test("Typing matches the start of any word, ignoring case and accents")
    func search() {
        var list = PickList(rows: Self.apps, current: "All apps")
        list.query = "cl"
        #expect(list.visible.map(\.id) == ["Claude"])
        #expect(list.highlighted == "Claude")
        list.query = "CODE"
        #expect(list.visible.map(\.id) == ["T3 Code (Beta)"])
        list.query = "zz"
        #expect(list.visible.isEmpty)
        #expect(list.highlighted == nil)
        list.query = ""
        #expect(list.visible.count == Self.apps.count)
        #expect(list.highlighted == "All apps")
    }

    @Test("Accents and multi-word queries")
    func accents() {
        var list = PickList(
            rows: [.choice(id: "a", name: "Café Notes"), .choice(id: "b", name: "Notes")], current: nil)
        list.query = "cafe"
        #expect(list.visible.map(\.id) == ["a"])
        list.query = "café no"
        #expect(list.visible.map(\.id) == ["a"])
    }

    @Test("Clearing the search goes back to the current choice")
    func clearingReturnsToCurrent() {
        var list = PickList(rows: Self.apps, current: "Mail")
        list.query = "cl"
        #expect(list.highlighted == "Claude")
        list.query = ""
        #expect(list.highlighted == "Mail")
    }

    @Test("Arrow keys move and stop at the ends")
    func arrows() {
        var list = PickList(rows: Self.apps, current: "Claude")
        list.move(by: 1)
        #expect(list.highlighted == "ChatGPT")
        list.move(by: -10)
        #expect(list.highlighted == "All apps")
        list.move(by: 100)
        #expect(list.highlighted == "Safari")
    }

    @Test("Arrow keys walk through the actions below the choices too")
    func arrowsReachActions() {
        let rows: [PickList.Row] = [
            .choice(id: "left", name: "Left ⌥"), .choice(id: "space", name: "⌥Space"),
            .action(id: "record", name: "Record shortcut…"),
        ]
        var list = PickList(rows: rows, current: "left")
        list.move(by: 2)
        #expect(list.highlighted == "record")
        #expect(list.picked == .action("record"))
    }

    @Test("Search leaves the actions out")
    func searchSkipsActions() {
        var list = PickList(rows: Self.apps + [.action(id: "more", name: "Claude settings…")], current: nil)
        list.query = "cl"
        #expect(list.visible.map(\.id) == ["Claude"])
    }

    @Test("Without search, typing jumps to the first name that starts with the letters")
    func typeSelect() {
        var list = PickList(rows: Array(Self.apps.prefix(7)), current: "All apps")
        list.jump(to: "g")
        #expect(list.highlighted == "Ghostty")
        list.jump(to: "ch")
        #expect(list.highlighted == "ChatGPT")
        list.jump(to: "q")
        #expect(list.highlighted == "ChatGPT")
    }

    @Test("Return picks the highlighted row; nothing when nothing matches")
    func picked() {
        var list = PickList(rows: Self.apps, current: "All apps")
        list.query = "cl"
        #expect(list.picked == .choice("Claude"))
        list.query = "zz"
        #expect(list.picked == nil)
    }

    @Test("Highlighting by pointer only takes rows that are showing")
    func highlight() {
        var list = PickList(rows: Self.apps, current: nil)
        list.query = "cl"
        list.highlight("Mail")
        #expect(list.highlighted == "Claude")
        list.highlight("Claude")
        #expect(list.highlighted == "Claude")
    }
}
