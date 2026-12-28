import AppKit
import Foundation
import MorseContext
import Testing

@testable import MorseDo
@testable import MorseOverlay
@testable import MorseShell

@MainActor final class Screen {
    var windows: [WindowList.Entry]
    init(_ windows: [WindowList.Entry]) { self.windows = windows }
}

@MainActor @Suite struct WorkOverlayTests {
    let display = Display(frame: CGRect(x: 0, y: 0, width: 1440, height: 900), scale: 2)
    let window = CGRect(x: 200, y: 100, width: 800, height: 600)

    func overlay(_ list: @escaping @MainActor () -> [WindowList.Entry]) -> (WorkOverlay, CALayer) {
        let host = CALayer()
        let overlay = WorkOverlay(windows: list, displays: { [display] in [display] }, every: .seconds(60))
        overlay.hosts = { _ in host }
        overlay.reduceMotion = { false }
        overlay.plainLook = { false }
        return (overlay, host)
    }

    @Test("Drive balances pointer suppression on renewal, interruption, timeout and failed hide")
    func pointerOwnership() async throws {
        var hides = 0
        var shows = 0
        let pointer = DrivePointer(
            hide: {
                hides += 1; return true
            }, show: { shows += 1 })
        pointer.cover(for: .zero)
        pointer.cover(for: .seconds(10))
        await Task.yield()
        #expect(hides == 1 && shows == 0)
        pointer.restore()
        pointer.restore()
        #expect(shows == 1)
        pointer.cover(for: .zero)
        try await awaitSession { shows == 2 }
        #expect(hides == 2 && shows == 2)
        let failed = DrivePointer(hide: { false }, show: { shows += 1 })
        failed.cover()
        failed.restore()
        #expect(shows == 2)
    }

    @Test("The window lights once and stays lit between steps: no flicker per step")
    func stays() throws {
        let (overlay, host) = overlay { [window] in [WindowList.Entry(id: 7, pid: 42, frame: window)] }
        defer { overlay.clear() }
        overlay.begin(.background)
        #expect(host.sublayers?.isEmpty != false)
        overlay.act(.init(.click, point: CGPoint(x: 400, y: 300), pid: 42, window: window))
        let light = try #require(host.sublayers?.first)
        #expect(light.opacity == 1)
        #expect(light.animation(forKey: "appear") != nil)
        light.removeAllAnimations()
        overlay.act(.init(.click, point: CGPoint(x: 600, y: 400), pid: 42, window: window))
        overlay.act(.init(.type, pid: 42, window: window))
        #expect(light.animation(forKey: "appear") == nil)
        #expect(light.opacity == 1)
        #expect(host.sublayers?.count == 2)
    }

    @Test("A click nods once and rings from the exact point")
    func click() throws {
        let (overlay, host) = overlay { [window] in [WindowList.Entry(id: 7, pid: 42, frame: window)] }
        defer { overlay.clear() }
        overlay.begin(.background)
        overlay.act(.init(.click, point: CGPoint(x: 400, y: 300), pid: 42, window: window))
        let cursorHost = try #require(host.sublayers?.last)
        let cursor = try #require(cursorHost.sublayers?.first)
        // Accessibility's y runs down: 900 - 300 on this display.
        #expect(cursor.position == CGPoint(x: 400, y: 600))
        overlay.act(.init(.click, point: CGPoint(x: 600, y: 400), pid: 42, window: window))
        #expect(cursor.animation(forKey: "travel") != nil)
        #expect(cursor.animation(forKey: "nod") != nil)
        let ring = try #require(cursorHost.sublayers?.last)
        #expect(ring !== cursor && ring.position == CGPoint(x: 600, y: 500))
    }

    @Test("Nothing is drawn by a focused password field, and the light skips a password at its edge")
    func passwords() throws {
        let (overlay, host) = overlay { [window] in [WindowList.Entry(id: 7, pid: 42, frame: window)] }
        defer { overlay.clear() }
        overlay.begin(.background)
        overlay.act(
            .init(
                .type, control: CGRect(x: 400, y: 300, width: 200, height: 24), pid: 42, window: window, password: true)
        )
        let cursor = try #require(host.sublayers?.last?.sublayers?.first)
        #expect(cursor.opacity == 0)
        let secret = CGRect(x: 210, y: 400, width: 200, height: 24)
        overlay.act(.init(.click, point: CGPoint(x: 800, y: 300), pid: 42, window: window, secrets: [secret]))
        overlay.refresh()
        #expect(host.sublayers?.first?.opacity == 0)
    }

    @Test("Another window in front covers the light and cursor where it overlaps, and hides the tab")
    func covered() throws {
        let list = Screen([WindowList.Entry(id: 7, pid: 42, frame: window)])
        let (overlay, host) = overlay { list.windows }
        defer { overlay.clear() }
        overlay.begin(.background)
        overlay.act(.init(.click, point: CGPoint(x: 400, y: 300), pid: 42, window: window))
        let light = try #require(host.sublayers?.first)
        let whole = try #require((light.mask as? CAShapeLayer)?.path?.boundingBoxOfPath)
        list.windows.insert(
            WindowList.Entry(id: 9, pid: 50, frame: CGRect(x: 0, y: 0, width: 1440, height: 400)), at: 0)
        overlay.refresh()
        let part = try #require((light.mask as? CAShapeLayer)?.path?.boundingBoxOfPath)
        #expect(part.height < whole.height)
        let tab = try #require(light.sublayers?.last)
        #expect(tab.isHidden)
        // Gone from the screen (another Space, minimised): nothing left lit.
        list.windows = []
        overlay.refresh()
        #expect(light.opacity == 0)
    }

    @Test("The light follows its window when it moves, and the cursor moves with it")
    func follows() throws {
        let screen = Screen([WindowList.Entry(id: 7, pid: 42, frame: window)])
        let (overlay, host) = overlay { screen.windows }
        defer { overlay.clear() }
        overlay.begin(.background)
        overlay.act(.init(.click, point: CGPoint(x: 400, y: 300), pid: 42, window: window))
        let cursor = try #require(host.sublayers?.last?.sublayers?.first)
        cursor.removeAllAnimations()
        let frame = window.offsetBy(dx: 50, dy: 20)
        screen.windows = [WindowList.Entry(id: 7, pid: 42, frame: frame)]
        overlay.refresh()
        #expect(cursor.position == CGPoint(x: 450, y: 580))
        // Carried with the window: no fade in again, no travel.
        #expect(cursor.animationKeys() == nil)
        #expect(overlay.tracked?.frame == frame)
    }

    @Test("Drive lights one tracked window, with a soft tip, no tab, no dimmer and no peek")
    func drive() throws {
        let screen = Screen([WindowList.Entry(id: 7, pid: 42, frame: window)])
        let (overlay, host) = overlay { screen.windows }
        defer { overlay.clear() }
        overlay.begin(.drive)
        #expect(host.sublayers?.isEmpty != false)
        overlay.act(.init(.click, point: CGPoint(x: 400, y: 300), pid: 42, window: window))
        let lit = try #require(overlay.lit)
        #expect(lit.shown?.id == 7)
        #expect(lit.tab.isHidden && overlay.peek == nil)
        #expect(
            lit.edge.path?.boundingBoxOfPath == WorkArea.edge(around: CGRect(x: 200, y: 200, width: 800, height: 600)))
        #expect(host.sublayers?.count == 2)
        let strips = try #require(lit.pixels?.root.sublayers)
        #expect(strips.count == 4 && strips.allSatisfy { $0.contents != nil })
        #expect(lit.cursor.root.position == CGPoint(x: 400, y: 600))
        #expect(lit.cursor.pointer.path?.boundingBoxOfPath.width ?? 0 > 28)
        #expect(lit.cursor.face.sublayers?.count == 2)
        overlay.act(.init(.click, point: CGPoint(x: 600, y: 400), pid: 42, window: window))
        #expect(lit.cursor.root.animation(forKey: "stretch") != nil)
        #expect(lit.cursor.root.animation(forKey: "nod") != nil)
        let turn = try #require(lit.cursor.face.sublayers?.first?.animation(forKey: "look") as? CAKeyframeAnimation)
        #expect(turn.keyTimes?.count == 4)
        overlay.act(.init(.point, point: CGPoint(x: 320, y: 260), pid: 42, window: window))
        overlay.followDrag(at: CGPoint(x: 500, y: 320))
        #expect(lit.cursor.root.position == CGPoint(x: 500, y: 580))
        #expect(lit.cursor.root.animation(forKey: "travel") == nil)
        screen.windows = [WindowList.Entry(id: 8, pid: 42, frame: window)]
        overlay.refresh()
        #expect(lit.light.opacity == 0 && lit.cursor.root.opacity == 0)
        overlay.clear()
        #expect(host.sublayers?.isEmpty != false)
    }

    @Test("Drive respects reduced motion and a solid high-contrast edge")
    func accessibleDrive() throws {
        let (overlay, _) = overlay { [window] in [.init(id: 1, pid: 42, frame: window)] }
        defer { overlay.clear() }
        overlay.plainLook = { true }
        overlay.reduceMotion = { true }
        overlay.begin(.drive)
        for x in [400, 600] {
            overlay.act(.init(.click, point: CGPoint(x: x, y: 400), pid: 42, window: window))
        }
        let lit = try #require(overlay.lit)
        #expect(lit.pixels == nil && lit.glow.isHidden)
        #expect(lit.cursor.root.animation(forKey: "travel") == nil)
        #expect(lit.cursor.root.animation(forKey: "nod") == nil)
        overlay.end(.done)
        #expect(lit.cursor.face.sublayers?.first?.animation(forKey: "blink") == nil)
    }

    @Test("Typing into a named field parks by that field when the caret is in another one")
    func namedField() throws {
        let (overlay, host) = overlay { [window] in [WindowList.Entry(id: 7, pid: 42, frame: window)] }
        defer { overlay.clear() }
        overlay.begin(.background)
        let field = CGRect(x: 400, y: 300, width: 200, height: 24)
        let elsewhere = CGRect(x: 700, y: 500, width: 2, height: 16)
        overlay.act(.init(.type, control: field, caret: elsewhere, pid: 42, window: window))
        let cursor = try #require(host.sublayers?.last?.sublayers?.first)
        // Local, y-up: the window is at 200...800 across and 200...800 up on this display.
        let bounds = CGRect(x: 200, y: 200, width: 800, height: 600)
        let byField = CompanionPlan.at(.zero, control: CGRect(x: 400, y: 576, width: 200, height: 24), in: bounds)
        #expect(cursor.position == byField.tip)
        overlay.clear()
        overlay.begin(.background)
        let inside = CGRect(x: 450, y: 304, width: 2, height: 16)
        overlay.act(.init(.type, control: field, caret: inside, pid: 42, window: window))
        let parked = CompanionPlan.parked(
            beside: CGRect(x: 450, y: 580, width: 2, height: 16), in: bounds, avoiding: [])
        let again = try #require(host.sublayers?.last?.sublayers?.first)
        #expect(again.position == parked.tip)
    }

    @Test("A window that leaves the screen stays the one: its sibling never takes the light")
    func keepsWindow() throws {
        let sibling = WindowList.Entry(id: 8, pid: 42, frame: CGRect(x: 1050, y: 100, width: 300, height: 400))
        let screen = Screen([WindowList.Entry(id: 7, pid: 42, frame: window), sibling])
        let (overlay, _) = overlay { screen.windows }
        defer { overlay.clear() }
        overlay.begin(.background)
        overlay.act(.init(.click, point: CGPoint(x: 400, y: 300), pid: 42, window: window))
        #expect(overlay.tracked?.id == 7)
        screen.windows = [sibling]
        overlay.refresh()
        #expect(overlay.tracked == nil)
        screen.windows = [WindowList.Entry(id: 7, pid: 42, frame: window), sibling]
        overlay.refresh()
        #expect(overlay.tracked?.id == 7)
    }

    @Test("A click outside the planned window lights the window it lands in")
    func lands() throws {
        let other = WindowList.Entry(id: 9, pid: 50, frame: CGRect(x: 1050, y: 100, width: 300, height: 400))
        let (overlay, _) = overlay { [window] in [WindowList.Entry(id: 7, pid: 42, frame: window), other] }
        defer { overlay.clear() }
        overlay.begin(.background)
        overlay.act(
            .init(
                .click, point: CGPoint(x: 1100, y: 300), pid: 42, window: window,
                others: [CGRect(x: 300, y: 200, width: 60, height: 24)]))
        #expect(overlay.tracked?.id == 9)
        overlay.act(.init(.click, point: CGPoint(x: 400, y: 300), pid: 42, window: window))
        #expect(overlay.tracked?.id == 7)
    }
}
