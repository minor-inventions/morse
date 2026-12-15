import Foundation
import Testing

@testable import MorseControl

@Suite("Choosing a desktop action")
struct ControlGestureTests {
    let left = ControlTarget(id: 1, name: "Apricot", role: .item, frame: .init(x: 75, y: 200, width: 50, height: 24))
    let right = ControlTarget(id: 2, name: "Basket", role: .item, frame: .init(x: 180, y: 200, width: 50, height: 24))
    @Test func gestures() throws {
        for (text, kind) in [
            ("Double-click Apricot", ControlGesture.doubleClick), ("Right click Apricot.", .rightClick),
            ("Hover over Apricot", .hover), ("Scroll down in Apricot", .scroll(.down)),
        ] {
            let action = try #require(ControlCommand.parse(text)?.first)
            #expect(action.resolve(in: [left, right]) == .ready(.gesture(kind, left, nil)))
            #expect(action.resolve(in: [right]) == .missing)
            #expect(action.resolve(in: [left, left, right]) == .ambiguous)
        }
    }

    @Test("Choose is a menu operation, even when a writable field has the requested name")
    func choose() throws {
        let command = try #require(ControlCommand.parse("Choose Large from Size")?.first)
        let menu = ControlTarget(id: 1, name: "Size", role: .menu)
        #expect(command.resolve(in: [menu]) == .ready(.gesture(.choose("Large"), menu, nil)))
        #expect(command.resolve(in: [menu, menu]) == .ambiguous)
        #expect(command.resolve(in: []) == .missing)
        for target in [
            ControlTarget(id: 1, name: "Size", role: .item),
            .init(id: 1, name: "Size", role: .field),
            .init(id: 1, name: "Size", role: .field, focused: true, selection: NSRange(location: 2, length: 0)),
            .init(id: 1, name: "Size", role: .field, focused: true, selection: NSRange(location: 0, length: 8)),
            .init(id: 1, name: "Size", role: .canvas),
        ] {
            #expect(command.resolve(in: [target]) == .missing)
        }
    }

    @Test func dragRequiresBoth() throws {
        let drag = try #require(ControlCommand.parse("Drag Apricot to Basket")?.first)
        #expect(drag.resolve(in: [left, right]) == .ready(.gesture(.drag, left, right)))
        #expect(drag.resolve(in: [left]) == .missing)
        #expect(drag.resolve(in: [left, right, right]) == .ambiguous)
        #expect(ControlCommand.parse("Drag Apricot to Apricot") == nil)
        #expect(
            ControlCommand.parse("Drag Apricot to Trash")?.first?.resolve(in: [
                left, .init(id: 2, name: "Trash", role: .item),
            ]) == .ready(.show(.init(id: 2, name: "Trash", role: .item))))
    }

    @Test func namedCommands() {
        #expect(ControlCommand.parse("Move this window to the left half") == [.window(.left)])
        #expect(ControlCommand.parse("Maximize this window") == [.window(.fill)])
        #expect(ControlCommand.parse("Choose View > Show Sidebar") == [.menu(["View", "Show Sidebar"])])
        #expect(ControlCommand.parse("Choose File > Delete") == nil)
        #expect(ControlCommand.parse("Choose File > ") == nil)
        #expect(ControlCommand.parse("Press Command S") == nil)
        #expect(ControlCommand.parse("Press down arrow") == [.key(.arrowDown)])
        #expect(ControlCommand.parse("Type Drag Apricot to Basket") == [.type("Drag Apricot to Basket")])
        #expect(
            ControlCommand.parse("Check off Pack passport and Charge camera") == [
                .set("Pack passport", true), .set("Charge camera", true),
            ])
        #expect(
            ControlCommand.parse("Turn on Line Numbers and turn off Wrap Lines") == [
                .set("Line Numbers", true), .set("Wrap Lines", false),
            ])
    }

    @Test func windows() {
        let desktop = CGRect(x: -1781, y: -140, width: 1781, height: 1010)
        let left = ControlWindow.left.frame(in: desktop)
        let right = ControlWindow.right.frame(in: desktop)
        #expect(left.maxX == right.minX)
        #expect(left.union(right) == desktop)
        #expect(ControlWindow.fill.frame(in: desktop) == desktop)
    }

    @Test func coordinateSpace() {
        let screen = CGRect(x: -500, y: 200, width: 500, height: 240)
        let pixels = CGSize(width: 1000, height: 480)
        #expect(CuaImage.point(CGPoint(x: -370, y: 333), in: screen, pixels: pixels) == CGPoint(x: 260, y: 266))
        #expect(CuaImage.point(CGPoint(x: -501, y: 330), in: screen, pixels: pixels) == nil)
        #expect(CuaImage.point(CGPoint(x: 0, y: 330), in: screen, pixels: pixels) == nil)
        #expect(CuaImage.point(CGPoint(x: -430, y: 230), in: screen, pixels: .zero) == nil)
    }
}
