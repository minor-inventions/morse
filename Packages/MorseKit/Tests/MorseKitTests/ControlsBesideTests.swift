import CoreGraphics
import Foundation
import MorseContext
import Testing

@testable import MorseDo

@Suite struct ControlsBesideTests {
    private func control(
        _ number: Int, _ label: String?, _ frame: CGRect, role: String = "button", value: String? = nil
    ) -> AppControl {
        AppControl(
            number: number, role: role, label: label, value: value, frame: frame, secure: role == "secure text field")
    }

    private func word(_ text: String, _ x: CGFloat, _ y: CGFloat, width: CGFloat = 80) -> AppControls.Word {
        AppControls.Word(text, frame: CGRect(x: x, y: y, width: width, height: 16))
    }

    @Test("A row's star is told by its own row, however far across it the text is")
    func rows() {
        let stars = (0..<3).map {
            control($0 + 1, "Star", CGRect(x: 0, y: CGFloat($0) * 24, width: 16, height: 16), role: "checkbox")
        }
        let senders = ["Ana", "Ben", "Cleo"], subjects = ["Lunch", "Invoice", "Photos"]
        let words = (0..<3).flatMap {
            [word(senders[$0], 60, CGFloat($0) * 24), word(subjects[$0], 400, CGFloat($0) * 24)]
        }
        let told = AppControls.telling(stars, by: words)
        #expect(told.map(\.beside) == [["Ana", "Lunch"], ["Ben", "Invoice"], ["Cleo", "Photos"]])
        #expect(PlannerPrompt.name(told[1]) == #"checkbox "Star" beside "Ben", "Invoice""#)
    }

    @Test("A card's button is told by the text above it, not by the next card's title just below")
    func cards() {
        let buttons = (0..<2).map {
            control($0 + 1, "Add to cart", CGRect(x: 0, y: CGFloat($0) * 120 + 60, width: 90, height: 24))
        }
        let words = [word("Lamp", 0, 0), word("$30", 0, 36), word("Mug", 0, 110), word("$8", 0, 156)]
        #expect(AppControls.telling(buttons, by: words).map(\.beside) == [["$30", "Lamp"], ["$8", "Mug"]])
    }

    @Test("A title just under one card's button and well above its own is given to neither")
    func ambiguous() {
        let buttons = [20, 130].enumerated().map {
            control($0 + 1, "Add to cart", CGRect(x: 0, y: CGFloat($1), width: 90, height: 24))
        }
        let told = AppControls.telling(buttons, by: [word("Mug", 0, 54)])
        #expect(told.map(\.beside) == [[], []])
        // A caption right under its own icon still names it.
        #expect(AppControls.telling(buttons, by: [word("Mug", 0, 46)]).map(\.beside) == [["Mug"], []])
    }

    @Test("An indented row keeps its own title, not its parent's just above")
    func indented() {
        let boxes = [(0.0, 0.0), (24, 24)].enumerated().map {
            control($0 + 1, nil, CGRect(x: $1.0, y: $1.1, width: 16, height: 16), role: "checkbox")
        }
        let told = AppControls.telling(boxes, by: [word("Trip", 60, 0), word("Tickets", 84, 24)])
        #expect(told.map(\.beside) == [["Trip"], ["Tickets"]])
        // Right over the child's box, it could be either's.
        #expect(AppControls.telling(boxes, by: [word("Trip", 32, 0)]).map(\.beside) == [[], []])
    }

    @Test("A card's title level with another card's button names neither")
    func staggered() {
        let buttons = [(96.0, 64.0), (240, 40)].enumerated().map {
            control($0 + 1, "Add to cart", CGRect(x: $1.0, y: $1.1, width: 90, height: 24))
        }
        #expect(AppControls.telling(buttons, by: [word("Mug", 0, 40)]).map(\.beside) == [[], []])
        for x in [90.0, 96, 112] {
            let columns = [(0.0, 40.0), (x, 64)].enumerated().map {
                control($0 + 1, "Add to cart", CGRect(x: $1.0, y: $1.1, width: 90, height: 24))
            }
            #expect(AppControls.telling(columns, by: [word("Lamp", x, 40)]).map(\.beside) == [[], []])
        }
    }

    @Test("Another control's label tells twins apart; names of their own and passwords are left alone")
    func others() {
        let told = AppControls.telling(
            [
                control(1, "Milk", CGRect(x: 0, y: 0, width: 16, height: 16), role: "checkbox"),
                control(2, "Remove", CGRect(x: 100, y: 0, width: 16, height: 16)),
                control(3, "Eggs", CGRect(x: 0, y: 30, width: 16, height: 16), role: "checkbox"),
                control(4, "Remove", CGRect(x: 100, y: 30, width: 16, height: 16)),
                control(5, nil, CGRect(x: 0, y: 60, width: 90, height: 16), role: "secure text field"),
                control(6, nil, CGRect(x: 0, y: 90, width: 90, height: 16), role: "secure text field"),
            ], by: [word("Remove", 100, 0)])
        #expect(told.map(\.beside) == [[], ["Milk"], [], ["Eggs"], [], []])
    }

    @Test("A tab's Close is told by its tab, not by the next one, and never by what's around them all")
    func inside() {
        let names = ["Inbox", "Shop", "Lists"]
        let tabs = names.enumerated().map {
            control($0 + 1, $1, CGRect(x: CGFloat($0) * 140, y: 0, width: 156, height: 35), role: "tab")
        }
        let closes = names.indices.map {
            control($0 + 5, "Close", CGRect(x: CGFloat($0) * 140 + 126, y: 10, width: 16, height: 16))
        }
        let bar = control(9, "Tab strip", CGRect(x: 0, y: 0, width: 500, height: 35), role: "group")
        let told = AppControls.telling(tabs + closes + [bar], by: [])
        #expect(told.filter { $0.label == "Close" }.map(\.beside) == names.map { [$0] })
    }
}
