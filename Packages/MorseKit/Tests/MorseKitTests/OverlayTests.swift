import AppKit
import Testing

@testable import MorseCore
@testable import MorseOverlay

/// The overlay never gets in the way (docs/adr/0028-morse-draws-on-the-screen-in-a-click-through-ove.md).
@MainActor
@Suite struct OverlayPanelTests {
    @Test("The overlay lets every click through and never takes focus")
    func clickThrough() {
        let panel = OverlayCanvas.makePanel(frame: CGRect(x: 0, y: 0, width: 800, height: 600))
        #expect(panel.ignoresMouseEvents)
        #expect(!panel.canBecomeKey)
        #expect(!panel.canBecomeMain)
        #expect(panel.styleMask.contains(.nonactivatingPanel))
        #expect(panel.styleMask.contains(.borderless))
        #expect(!panel.isOpaque && panel.backgroundColor == .clear && !panel.hasShadow)
    }

    @Test("It's above full-screen apps and on every Space, and out of ⌘-Tab and Mission Control")
    func everywhere() {
        let panel = OverlayCanvas.makePanel(frame: CGRect(x: 0, y: 0, width: 800, height: 600))
        #expect(panel.level >= .statusBar)
        #expect(panel.collectionBehavior.contains(.canJoinAllSpaces))
        #expect(panel.collectionBehavior.contains(.fullScreenAuxiliary))
        #expect(panel.collectionBehavior.contains(.ignoresCycle))
        #expect(panel.collectionBehavior.contains(.stationary))
        #expect(!panel.hidesOnDeactivate)
    }
}

/// The motion rules (docs/design/marks.md, ADR 0031's curves).
@MainActor
@Suite struct MarkMotionTests {
    @Test("Every entrance eases out under 300 ms; exits are quicker; nothing starts from zero size")
    func budgets() {
        for timing in [
            MarkMotion.draw, MarkMotion.appear, MarkMotion.leave, MarkMotion.reducedIn, MarkMotion.reducedOut,
        ] {
            #expect(timing.duration < 0.3)
        }
        #expect(MarkMotion.draw.duration + MarkMotion.headDelay < 0.45)
        #expect(MarkMotion.leave.duration < MarkMotion.draw.duration)
        #expect(MarkMotion.leave.duration < MarkMotion.appear.duration)
        for curve in [MarkMotion.draw.curve, MarkMotion.appear.curve, MarkMotion.leave.curve] {
            #expect(curve == .easeOut)
            // Fast at the start: a quarter of the way in, it's well over half done.
            #expect(curve.value(at: 0.25) > 0.6)
        }
        #expect(MarkMotion.startScale >= 0.9 && MarkMotion.startScale < 1)
    }

    @Test("The curve runs from 0 to 1 and never goes back")
    func curve() {
        let curve = Pill.Curve.easeOut
        #expect(abs(curve.value(at: 0)) < 1e-6 && abs(curve.value(at: 1) - 1) < 1e-6)
        var last = -1.0
        for step in 0...100 {
            let value = curve.value(at: Double(step) / 100)
            #expect(value >= last - 1e-9)
            last = value
        }
    }

    @Test(
        "A mark draws on from nothing to whole, and leaves the way it came",
        arguments: Mark.Kind.allCases.filter { $0 != .clear })
    func poses(_ kind: Mark.Kind) {
        let bounds = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let placed = Placed(kind, CGRect(x: 600, y: 400, width: 80, height: 24), text: "Export")
        let mark = DrawnMark(placed, at: placed.rect, in: bounds, style: .morse, scale: 2)
        #expect(!mark.parts.isEmpty)
        mark.pose(at: 0)
        #expect(Self.visible(mark) < 0.01)
        mark.pose(at: 1)
        #expect(Self.visible(mark) > 0.99)
        for case .grow(let layer, _) in mark.parts {
            mark.pose(at: 0)
            #expect(layer.transform.m11 >= MarkMotion.startScale - 1e-6)
        }
        mark.pose(at: 1, leaving: true)
        #expect(Self.visible(mark) < 0.01)
        mark.pose(at: 0, reduceMotion: true)
        #expect(mark.root.opacity < 0.01)
        mark.pose(at: 1, reduceMotion: true)
        #expect(mark.root.opacity > 0.99)
    }

    /// How much of the mark shows: the most of any part.
    static func visible(_ mark: DrawnMark) -> Double {
        mark.parts.map { part -> Double in
            switch part {
            case .stroke(let layer, _): Double(layer.strokeEnd - layer.strokeStart) * Double(layer.opacity)
            case .grow(let layer, _), .slide(let layer, _, _): Double(layer.opacity)
            }
        }.max() ?? 0
    }

    @Test("Pointers come straight in from the side facing the middle when nothing is in the way")
    func approach() {
        let bounds = CGRect(x: 0, y: 0, width: 1000, height: 800)
        let right = ArrowGeometry.plan(
            to: CGRect(x: 900, y: 380, width: 40, height: 40), length: 30, avoid: [], bounds: bounds)
        #expect(right.out == CGVector(dx: -1, dy: 0) && right.tip == CGPoint(x: 894, y: 400))
        // A toolbar button at the top (y up here): from below, at the middle of its bottom edge.
        let top = ArrowGeometry.plan(
            to: CGRect(x: 700, y: 740, width: 70, height: 26), length: 30, avoid: [], bounds: bounds)
        #expect(top.out == CGVector(dx: 0, dy: -1) && top.tip == CGPoint(x: 735, y: 734))
    }
}
