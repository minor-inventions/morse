import CoreGraphics
import Testing

@testable import MorseOverlay

/// Marks are drawn only on a real place in their window, and never near a password.
@Suite struct PlacementTests {
    static let window = CGRect(x: 100, y: 80, width: 800, height: 600)
    static let share = CGRect(x: 700, y: 100, width: 60, height: 24)
    static let password = CGRect(x: 300, y: 400, width: 200, height: 24)
    static let signIn = CGRect(x: 300, y: 440, width: 80, height: 24)
    static let placement = Placement(window: window, secrets: [password])

    @Test("A place in the window is drawn on as it is; clear clears")
    func drawn() {
        #expect(Self.placement.place(Mark(.circle, .element(1)), on: Self.share) == .draw(Placed(.circle, Self.share)))
        guard case .draw(let label) = Self.placement.place(Mark(.label, .element(6), text: "Here"), on: Self.share)
        else {
            Issue.record("label not drawn")
            return
        }
        #expect(label.text == "Here")
        #expect(Self.placement.place(Mark(.clear), on: nil) == .clear)
    }

    @Test(
        "Nothing found, no size, outside the window or not a number draws nothing",
        arguments: [
            nil, CGRect.zero, CGRect(x: 2000, y: 900, width: 50, height: 20),
            CGRect(x: CGFloat.infinity, y: 0, width: 10, height: 10),
        ])
    func nothing(_ rect: CGRect?) {
        #expect(Self.placement.place(Mark(.point, .element(1)), on: rect) == nil)
    }

    @Test("A password field and the room around it are never drawn on")
    func passwords() {
        #expect(Self.placement.place(Mark(.circle, .element(4)), on: Self.password) == nil)
        #expect(Self.placement.place(Mark(.point, .element(5)), on: Self.signIn) == nil)  // 16 pt under it
    }

    @Test("A spot only takes marks that point; a highlight or underline needs edges")
    func spots() {
        let spot = Mark(.point, .pixel(x: 1250, y: 60))
        #expect(Self.placement.place(spot, on: Self.share) == .draw(Placed(.point, Self.share)))
        #expect(Self.placement.place(Mark(.highlight, .pixel(x: 1250, y: 60)), on: Self.share) == nil)
    }

    @Test("Arrows and labels are told what's beside the target, not what holds it")
    func avoid() {
        let beside = CGRect(x: 620, y: 100, width: 70, height: 24)
        let toolbar = CGRect(x: 100, y: 90, width: 800, height: 44)
        let placement = Placement(window: Self.window, others: [Self.share, beside, toolbar])
        guard case .draw(let placed) = placement.place(Mark(.arrow, .element(1), text: "here"), on: Self.share) else {
            Issue.record("not drawn")
            return
        }
        #expect(placed.avoid == [beside])
    }

    @Test("A mark follows its window if it moved, and is dropped if it changed size or went away")
    func follow() {
        let rect = CGRect(x: 10, y: 10, width: 5, height: 5)
        let then = CGRect(x: 0, y: 0, width: 100, height: 100)
        #expect(Placement.follow(rect, from: then, to: then) == rect)
        #expect(Placement.follow(rect, from: then, to: then.offsetBy(dx: 30, dy: -4)) == rect.offsetBy(dx: 30, dy: -4))
        #expect(Placement.follow(rect, from: then, to: CGRect(x: 0, y: 0, width: 140, height: 100)) == nil)
        #expect(Placement.follow(rect, from: then, to: nil) == nil)
        #expect(Placement.follow(rect, from: nil, to: nil) == rect)
    }
}

/// Accessibility's top-left points to each display's own bottom-left view, across displays.
@Suite struct ScreenGeometryTests {
    /// A 1512 × 982 Retina laptop, with a 1920 × 1080 display at 1x to its right, its top
    /// 200 pt higher, and a 1440 × 900 Retina display above the laptop.
    static let displays = [
        Display(frame: CGRect(x: 0, y: 0, width: 1512, height: 982), scale: 2),
        Display(frame: CGRect(x: 1512, y: 102, width: 1920, height: 1080), scale: 1),
        Display(frame: CGRect(x: 0, y: 982, width: 1440, height: 900), scale: 2),
    ]

    @Test("On the main display, y flips around its height")
    func main() {
        let rect = CGRect(x: 100, y: 50, width: 60, height: 24)
        #expect(ScreenGeometry.display(for: rect, in: Self.displays) == 0)
        #expect(
            ScreenGeometry.local(rect, on: Self.displays[0], displays: Self.displays)
                == CGRect(x: 100, y: 982 - 74, width: 60, height: 24))
    }

    @Test("On a display to the right, at 1x, higher up")
    func right() {
        // Its top edge is at AX y = 982 - 1182 = -200.
        let rect = CGRect(x: 1600, y: -150, width: 80, height: 30)
        #expect(ScreenGeometry.display(for: rect, in: Self.displays) == 1)
        let local = ScreenGeometry.local(rect, on: Self.displays[1], displays: Self.displays)
        #expect(local == CGRect(x: 88, y: 1080 - 50 - 30, width: 80, height: 30))
    }

    @Test("On a display above the main one, at negative Accessibility y")
    func above() {
        let rect = CGRect(x: 200, y: -800, width: 100, height: 40)
        #expect(ScreenGeometry.display(for: rect, in: Self.displays) == 2)
        let local = ScreenGeometry.local(rect, on: Self.displays[2], displays: Self.displays)
        // Its top is at Accessibility y -900; the rect's bottom is 140 pt below that.
        #expect(local == CGRect(x: 200, y: 760, width: 100, height: 40))
    }

    @Test("Edges land on each display's pixel grid: half points on Retina, whole points at 1x")
    func pixelGrid() {
        let rect = CGRect(x: 100.3, y: 50.2, width: 60.4, height: 24.1)
        let retina = ScreenGeometry.local(rect, on: Self.displays[0], displays: Self.displays)
        for value in [retina.minX, retina.minY, retina.maxX, retina.maxY] {
            #expect((value * 2).rounded() == value * 2)
        }
        let shifted = rect.offsetBy(dx: 1600, dy: -150)
        let plain = ScreenGeometry.local(shifted, on: Self.displays[1], displays: Self.displays)
        for value in [plain.minX, plain.minY, plain.maxX, plain.maxY] { #expect(value.rounded() == value) }
    }

    @Test("Straddling two displays, the mark goes where most of it is; off every display, nowhere")
    func straddle() {
        #expect(ScreenGeometry.display(for: CGRect(x: 1480, y: 100, width: 100, height: 20), in: Self.displays) == 1)
        #expect(ScreenGeometry.display(for: CGRect(x: 1500, y: 100, width: 20, height: 20), in: Self.displays) == 0)
        #expect(ScreenGeometry.display(for: CGRect(x: 5000, y: 5000, width: 20, height: 20), in: Self.displays) == nil)
    }
}
