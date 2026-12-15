import CoreGraphics
import MorseCore
import Testing

@Suite("Where Settings opens over the main window")
struct WindowCenteringTests {
    /// A 1470×956 laptop screen with a 33 pt menu bar, and a 1920×1080 display to its right.
    let laptop = CGRect(x: 0, y: 0, width: 1470, height: 923)
    let external = CGRect(x: 1470, y: -100, width: 1920, height: 1050)
    let settings = CGSize(width: 760, height: 560)

    @Test("Centered on the main window when there's room")
    func centered() {
        let main = CGRect(x: 185, y: 100, width: 1100, height: 720)
        let origin = WindowCentering.origin(for: settings, over: main, screens: [laptop, external])
        #expect(origin == CGPoint(x: 355, y: 180))
    }

    @Test(
        "Kept fully on the screen at each edge",
        arguments: [
            // Main window hanging off the left: Settings' left edge stops at the screen's.
            (CGRect(x: -900, y: 100, width: 1100, height: 720), CGPoint(x: 0, y: 180)),
            // Off the right (on a single screen).
            (CGRect(x: 1200, y: 100, width: 1100, height: 720), CGPoint(x: 710, y: 180)),
            // Off the bottom.
            (CGRect(x: 185, y: -600, width: 1100, height: 720), CGPoint(x: 355, y: 0)),
            // Up under the menu bar: the top stops below it.
            (CGRect(x: 185, y: 600, width: 1100, height: 720), CGPoint(x: 355, y: 363)),
        ])
    func clamped(main: CGRect, expected: CGPoint) {
        #expect(WindowCentering.origin(for: settings, over: main, screens: [laptop]) == expected)
    }

    @Test("On a second screen, centered there and kept inside that screen")
    func secondScreen() {
        let centered = CGRect(x: 2000, y: 0, width: 1100, height: 720)
        #expect(
            WindowCentering.origin(for: settings, over: centered, screens: [laptop, external])
                == CGPoint(x: 2170, y: 80))
        // Mostly on the external display, near its left edge: kept on it, not the laptop.
        let straddling = CGRect(x: 1300, y: 0, width: 1100, height: 720)
        #expect(
            WindowCentering.origin(for: settings, over: straddling, screens: [laptop, external])
                == CGPoint(x: 1470, y: 80))
    }

    @Test("A main window on no screen sends Settings onto the main display")
    func offScreen() {
        let lost = CGRect(x: 9000, y: 9000, width: 1100, height: 720)
        #expect(
            WindowCentering.origin(for: settings, over: lost, screens: [laptop, external])
                == CGPoint(x: 710, y: 363))
    }

    @Test("Bigger than the screen: the top-left corner stays reachable")
    func tooBig() {
        let huge = CGSize(width: 2000, height: 1200)
        let main = CGRect(x: 185, y: 100, width: 1100, height: 720)
        #expect(WindowCentering.origin(for: huge, over: main, screens: [laptop]) == CGPoint(x: 0, y: -277))
    }

    @Test("No screens at all: plain centering")
    func noScreens() {
        let main = CGRect(x: 185, y: 100, width: 1100, height: 720)
        #expect(WindowCentering.origin(for: settings, over: main, screens: []) == CGPoint(x: 355, y: 180))
    }
}
