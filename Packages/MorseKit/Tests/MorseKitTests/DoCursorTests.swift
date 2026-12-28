import AppKit
import Foundation
import MorseContext
import Testing

@testable import MorseDo
@testable import MorseOverlay
@testable import MorseShell

@Suite struct CompanionPlanTests {
    let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)

    @Test("The face rides below-right of the tip, the way Savi picked it")
    func defaultSide() {
        let plan = CompanionPlan.at(CGPoint(x: 600, y: 500), in: screen)
        #expect(plan.tip == CGPoint(x: 600, y: 500))
        #expect(plan.side == CGVector(dx: 1, dy: -1))
        #expect(plan.face == CGPoint(x: 617, y: 485))
        #expect(screen.contains(plan.frame))
    }

    @Test(
        "Near an edge the face changes sides and stays on screen",
        arguments: [CGPoint(x: 1430, y: 500), CGPoint(x: 600, y: 10), CGPoint(x: 1435, y: 8)])
    func flips(_ point: CGPoint) {
        let plan = CompanionPlan.at(point, in: screen)
        #expect(plan.side != CGVector(dx: 1, dy: -1))
        #expect(screen.contains(plan.frame))
        #expect(plan.tip == point)
    }

    @Test("On a named control the tip stops just inside its edge and the face keeps off its label")
    func control() {
        let button = CGRect(x: 500, y: 400, width: 120, height: 28)
        let plan = CompanionPlan.at(.zero, control: button, in: screen)
        #expect(plan.tip.y == button.minY + CompanionPlan.inset)
        #expect(abs(plan.tip.x - (button.minX + 0.32 * button.width)) < 0.01)
        let face = CGRect(x: plan.face.x - 10, y: plan.face.y - 8, width: 20, height: 16)
        #expect(!face.intersects(button))
        // A small control is pointed at in its middle.
        let box = CGRect(x: 300, y: 300, width: 16, height: 16)
        #expect(CompanionPlan.at(.zero, control: box, in: screen).tip.x == box.midX)
    }

    @Test("The face keeps off the control beside the target when another side is clear")
    func avoids() {
        let point = CGPoint(x: 600, y: 500)
        let below = CGRect(x: 605, y: 460, width: 60, height: 30)
        let plan = CompanionPlan.at(point, in: screen, avoiding: [below])
        #expect(!plan.frame.intersects(below))
        #expect(plan.tip == point)
    }

    @Test("Typing parks the tip just after the caret, the face below the line")
    func parked() {
        let caret = CGRect(x: 700, y: 300, width: 1, height: 16)
        let plan = CompanionPlan.parked(beside: caret, in: screen)
        #expect(plan.tip == CGPoint(x: 704, y: 300))
        #expect(plan.face.y < caret.minY)
    }

    @Test("It travels in under 300 ms however far, never waiting for the step")
    func travel() {
        let start = CGPoint(x: 0, y: 0)
        #expect(CompanionPlan.travel(from: start, to: start) == 0)
        var last = 0.0
        for distance in [10.0, 100, 400, 1000, 5000] {
            let time = CompanionPlan.travel(from: start, to: CGPoint(x: distance, y: 0))
            #expect(time < 0.3 && time >= last)
            last = time
        }
    }

    @Test("The eyes look down to type, up to wait, and lead along the way")
    func gaze() {
        #expect(CompanionPlan.eyes(.down).dy < 0)
        #expect(CompanionPlan.eyes(.up).dy > 0)
        #expect(CompanionPlan.eyes(.ahead) == .zero)
        let lead = CompanionPlan.eyes(.lead(CGVector(dx: 300, dy: 0)))
        #expect(lead.dx > 0 && lead.dy == 0)
    }

    @Test("Every companion motion fits the pill's budget, and nothing repeats")
    func budgets() {
        for time in [
            CompanionMotion.longestTravel, CompanionMotion.look, CompanionMotion.nod, CompanionMotion.ripple,
            CompanionMotion.blink,
        ] {
            #expect(time <= 0.3)
        }
        #expect(CompanionMotion.nodScale >= 0.8 && CompanionMotion.nodScale < 1)
    }
}

@Suite struct WorkAreaTests {
    @Test("What other windows leave visible: no overlaps, nothing covered, the rest kept")
    func visible() {
        let window = CGRect(x: 0, y: 0, width: 100, height: 100)
        let covers = [CGRect(x: 50, y: 50, width: 100, height: 100), CGRect(x: -10, y: 20, width: 30, height: 10)]
        let pieces = WorkArea.visible(window, minus: covers)
        let area = pieces.reduce(0) { $0 + $1.width * $1.height }
        #expect(abs(area - (10_000 - 2_500 - 200)) < 0.01)
        for (i, a) in pieces.enumerated() {
            for cover in covers { #expect(a.intersection(cover).width * a.intersection(cover).height <= 0) }
            for b in pieces[(i + 1)...] {
                let both = a.intersection(b)
                #expect(both.isNull || both.width * both.height <= 0)
            }
        }
        #expect(WorkArea.visible(window, minus: [window.insetBy(dx: -1, dy: -1)]).isEmpty)
    }

    @Test("The tab sits above the window; under the menu bar it goes below, filling the screen it tucks inside")
    func tab() {
        let screen = CGRect(x: 0, y: 0, width: 1440, height: 875)
        let size = CGSize(width: 220, height: WorkArea.tabHeight)
        let window = CGRect(x: 300, y: 200, width: 600, height: 400)
        let above = WorkArea.tab(size, for: window, on: screen)
        #expect(above.minY == window.maxY + WorkArea.tabGap)
        #expect(abs(above.midX - window.midX) < 0.01)
        let tall = CGRect(x: 300, y: 200, width: 600, height: 670)
        #expect(WorkArea.tab(size, for: tall, on: screen).maxY == tall.minY - WorkArea.tabGap)
        let full = screen
        let inside = WorkArea.tab(size, for: full, on: screen)
        #expect(screen.contains(inside) && full.contains(inside))
    }

    @Test("No edge beside a password field; a password deep inside the window leaves it lit")
    func passwords() {
        let window = CGRect(x: 0, y: 0, width: 800, height: 600)
        #expect(WorkArea.edgeAllowed(around: window, secrets: []))
        #expect(!WorkArea.edgeAllowed(around: window, secrets: [CGRect(x: 10, y: 300, width: 200, height: 24)]))
        #expect(WorkArea.edgeAllowed(around: window, secrets: [CGRect(x: 300, y: 300, width: 200, height: 24)]))
        let field = CGRect(x: 300, y: 300, width: 200, height: 24)
        #expect(!WorkArea.cursorAllowed(CGRect(x: 320, y: 260, width: 43, height: 38), secrets: [field]))
        #expect(WorkArea.cursorAllowed(CGRect(x: 320, y: 100, width: 43, height: 38), secrets: [field]))
    }
}

@Suite struct WindowListTests {
    let list = [
        WindowList.Entry(id: 1, pid: 10, frame: CGRect(x: 0, y: 0, width: 400, height: 300)),
        WindowList.Entry(id: 2, pid: 20, frame: CGRect(x: 100, y: 100, width: 600, height: 500)),
        WindowList.Entry(id: 3, pid: 20, frame: CGRect(x: 800, y: 100, width: 300, height: 300)),
    ]

    @Test("Morse's window is found by app and frame, else the app's window under it most")
    func find() {
        #expect(WindowList.find(pid: 20, frame: CGRect(x: 802, y: 99, width: 300, height: 300), in: list) == 3)
        #expect(WindowList.find(pid: 20, frame: CGRect(x: 150, y: 150, width: 100, height: 100), in: list) == 2)
        #expect(WindowList.find(pid: 20, frame: nil, in: list) == 2)
        #expect(WindowList.find(pid: 30, frame: nil, in: list) == nil)
    }

    @Test("Windows in front cover it; one gone from the screen is no longer tracked")
    func track() {
        #expect(WindowList.track(2, in: list)?.covers == [list[0].frame])
        #expect(WindowList.track(1, in: list)?.covers == [])
        #expect(WindowList.track(9, in: list) == nil)
    }
}

/// The window list a test changes between refreshes.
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
        let deadline = ContinuousClock.now + .seconds(1)
        while shows < 2 && ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(2)) }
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

@Suite struct DrivePillTests {
    @Test("Drive mode's pill says Morse has the pointer and how to take it back")
    func words() {
        let acting = SharedPill.Session(.acting("Clicking Send"), driving: true)
        #expect(SharedPill.assist(acting) == .working(SharedPill.driving))
        #expect(SharedPill.assist(SharedPill.Session(.acting("Clicking Send"))) == .working("Clicking Send"))
        var yielding = acting
        yielding.pointer = .waiting
        #expect(SharedPill.assist(yielding) == .working("Waiting for pointer · Esc twice to stop"))
        yielding.pointer = .checking
        #expect(SharedPill.assist(yielding) == .working("Checking the screen · Esc twice to stop"))
        yielding.escapeArmed = true
        #expect(SharedPill.assist(yielding) == .working("Esc again to stop"))
        let armed = SharedPill.Session(.acting("Clicking Send"), escapeArmed: true, driving: true)
        #expect(SharedPill.assist(armed) == .working("Esc again to stop"))
    }
}

@Suite struct ActivityTests {
    @Test("Each step says what it does and where; words alone show nothing")
    func steps() {
        let geometry = FrameGeometry(
            pixels: CGSize(width: 1000, height: 500), display: CGRect(x: 0, y: 0, width: 2000, height: 1000))
        let send = AppControl(
            number: 3, role: "button", label: "Send", value: nil, frame: CGRect(x: 10, y: 20, width: 60, height: 24))
        let secret = AppControl(
            number: 4, role: "secure text field", label: nil, value: nil,
            frame: CGRect(x: 10, y: 80, width: 200, height: 24),
            secure: true)
        let sight = Sight(
            app: "Mail", pid: 7, windowFrame: CGRect(x: 0, y: 0, width: 800, height: 600),
            picture: .init(jpeg: Data(), geometry: geometry), controls: [send, secret])
        let click = Activity.of(.click(PixelPoint(100, 50), button: .left, count: 1), on: sight)
        #expect(click?.kind == .click)
        #expect(click?.point == CGPoint(x: 200, y: 100))
        #expect(click?.secrets == [secret.frame])
        #expect(click?.others == [send.frame])
        let press = Activity.of(.pressControl(3), on: sight)
        #expect(press?.kind == .click && press?.control == send.frame)
        #expect(Activity.of(.typeInto(3, "hi"), on: sight)?.kind == .type)
        #expect(Activity.of(.type("hi"), on: sight)?.point == nil)
        #expect(Activity.of(.say("hi"), on: sight) == nil)
        #expect(Activity.of(.pressControl(9), on: sight) == nil)
    }
}

// The stills exist only in debug builds; `just test-e2e` builds the tests for release.
#if DEBUG
    @MainActor @Suite struct WorkOverlayStillTests {
        @Test("Every still renders; MORSE_STILLS=<folder> saves them as PNGs for review")
        func stills() throws {
            let shots = WorkOverlay.stills(scale: 1)
            #expect(shots.count == 3 * 6 + 3 + 2)
            guard let folder = ProcessInfo.processInfo.environment["MORSE_STILLS"] else { return }
            for shot in WorkOverlay.stills(scale: 2) {
                let url = URL(fileURLWithPath: folder).appendingPathComponent("\(shot.name).png")
                let data = try #require(
                    NSBitmapImageRep(cgImage: shot.image).representation(using: .png, properties: [:]))
                try data.write(to: url)
            }
        }
    }
#endif
