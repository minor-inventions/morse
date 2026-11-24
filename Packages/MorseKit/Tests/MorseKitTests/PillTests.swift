import CoreGraphics
import MorseCore
import Testing

@Suite("The pill at the bottom of the screen")
struct PillTests {
    @Test(
        "Shows what Morse is doing",
        arguments: [
            (Pill.Phase.idle, false, Pill.idle),
            (.loading, false, .idle),
            (.listening, false, .listening),
            (.listening, true, .handsFree),
            (.working, false, .working),
            (.working, true, .working),
            (.problem, false, .idle),
        ])
    func state(phase: Pill.Phase, handsFree: Bool, expected: Pill) {
        #expect(Pill(phase, handsFree: handsFree) == expected)
    }

    // A 1440×900 screen with a 24 pt menu bar.
    let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
    let size = CGSize(width: 120, height: 30)

    @Test("Sits just above the Dock, centered")
    func aboveDock() {
        let visible = CGRect(x: 0, y: 70, width: 1440, height: 806)  // Dock 70 pt tall
        let frame = Pill.frame(size: size, screen: screen, visible: visible)
        #expect(frame == CGRect(x: 660, y: 80, width: 120, height: 30))
    }

    @Test("Sits near the bottom edge when the Dock is hidden or the app is full screen")
    func noDock() {
        let frame = Pill.frame(size: size, screen: screen, visible: screen)
        #expect(frame == CGRect(x: 660, y: 12, width: 120, height: 30))
    }

    @Test("Stays clear of a Dock on the left, centered in the space that's left")
    func dockOnLeft() {
        let visible = CGRect(x: 80, y: 0, width: 1360, height: 876)
        let frame = Pill.frame(size: size, screen: screen, visible: visible)
        #expect(frame == CGRect(x: 700, y: 12, width: 120, height: 30))
    }

    @Test("Works on a second display placed to the right")
    func secondDisplay() {
        let second = CGRect(x: 1440, y: 0, width: 1920, height: 1080)
        let visible = CGRect(x: 1440, y: 0, width: 1920, height: 1055)
        let frame = Pill.frame(size: size, screen: second, visible: visible)
        #expect(frame == CGRect(x: 2340, y: 12, width: 120, height: 30))
    }

    @Test(
        "Voice level: silence is flat, a loud voice is full",
        arguments: [
            (Float(0), 0.0),
            (Audio.silence, 0.0),
            (Float(0.1), 1.0),
            (Float(0.5), 1.0),
        ])
    func level(loudness: Float, expected: Double) {
        #expect(Pill.level(loudness) == expected)
    }

    @Test("Voice level rises with loudness")
    func levelRises() {
        let soft = Pill.level(0.01)
        let normal = Pill.level(0.03)
        #expect(soft > 0 && soft < normal && normal < 1)
    }
}

@Suite("The pill's hands-free clock")
struct PillClockTests {
    @Test(
        "Minutes and seconds", arguments: [(0.0, "0:00"), (12.4, "0:12"), (59.9, "0:59"), (60, "1:00"), (125, "2:05")])
    func clock(seconds: Double, expected: String) {
        #expect(Pill.clock(seconds) == expected)
    }
}

@Suite("Where the pill takes clicks")
struct PillClickAreaTests {
    @Test(
        "Only the idle line and hands-free take clicks",
        arguments: [
            (Pill.idle, true), (.handsFree, true), (.listening, false), (.working, false),
        ])
    func clickable(pill: Pill, takesClicks: Bool) {
        #expect((Pill.clickArea(pill, panel: CGRect(x: 0, y: 0, width: 240, height: 56)) != nil) == takesClicks)
    }

    @Test("The area sits on the drawn pill, bottom-centered, not the whole panel")
    func idleArea() {
        let panel = CGRect(x: 600, y: 72, width: 240, height: 56)
        let area = Pill.clickArea(.idle, panel: panel)
        #expect(area == CGRect(x: 670, y: 80, width: 100, height: 30))
    }
}
