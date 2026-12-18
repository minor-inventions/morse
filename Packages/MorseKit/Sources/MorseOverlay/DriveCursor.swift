import AppKit

/// Feedback for events Drive already posted. No event posting, polling or cursor APIs.
@MainActor
public final class DriveCursor {
    private let canvas = OverlayCanvas()
    private var drawing: CALayer?
    private var expiry: Task<Void, Never>?
    public enum Gesture { case tap, drag, drop }
    private var motion: CursorMotion?
    private var dragging = false
    private var direction: CGVector?

    public init() {}

    public func clear() {
        expiry?.cancel()
        expiry = nil
        drawing?.removeFromSuperlayer()
        drawing = nil
        motion = nil
        canvas.clear()
        dragging = false
        direction = nil
    }

    /// Called only for Morse's tagged left-button events. A drag is one continuous
    /// movement, even when the pointer crosses the middle of the screen.
    public func show(at point: CGPoint, gesture: Gesture) {
        let moving = gesture == .drag
        let reduced = canvas.reduceMotion()
        if reduced && moving { return }
        let displays = NSScreen.screens.map { Display(frame: $0.frame, scale: $0.backingScaleFactor) }
        let target = CGRect(x: point.x - 5, y: point.y - 5, width: 10, height: 10)
        guard let i = ScreenGeometry.display(for: target, in: displays) else { return clear() }
        let display = displays[i]
        let rect = ScreenGeometry.local(target, on: display, displays: displays)
        let bounds = CGRect(origin: .zero, size: display.frame.size)
        let magnet = gesture != .tap
        guard
            let plan = CursorPlan.choose(
                for: rect, in: bounds, avoiding: [], intent: magnet ? .carry : .tap,
                preferred: direction)
        else { return clear() }

        let panel = canvas.panel(for: display)
        guard let host = panel.contentView?.layer else { return clear() }
        // MacWindows.topmost skips only our non-sharing panels. Never intercept
        // the next Drive action or obscure its safety check.
        panel.sharingType = .none
        draw(plan, on: host, scale: display.scale, gesture: gesture, reduced: reduced)
        if !panel.isVisible { panel.orderFrontRegardless() }
    }

    func draw(_ plan: CursorPlan, on host: CALayer, scale: CGFloat, gesture: Gesture, reduced: Bool) {
        let moving = gesture == .drag
        let continuing = dragging && gesture != .tap && drawing?.superlayer === host && direction == plan.out
        if continuing, let drawing {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            drawing.position = plan.hand
            CATransaction.commit()
        } else {
            clear()
            let layer = CALayer()
            layer.position = plan.hand
            let art = CursorArt(plan: plan, style: .morse, scale: scale)
            let tool = art.tool(lens: nil)
            if !reduced, gesture == .tap, let finger = tool as? CAShapeLayer {
                DrawnMark.reach(finger, at: 0)
            }
            let face = art.face()
            if !reduced { motion = CursorMotion(face: face, tool: tool, plan: plan) }
            for piece in [face, tool] {
                piece.position.x -= plan.hand.x
                piece.position.y -= plan.hand.y
                layer.addSublayer(piece)
            }
            host.addSublayer(layer)
            drawing = layer
            direction = plan.out
            let appear = CABasicAnimation(keyPath: "opacity")
            appear.fromValue = 0
            appear.toValue = 1
            appear.duration = reduced ? MarkMotion.reducedIn.duration : 0.06
            layer.add(appear, forKey: "arrival")
        }
        if !continuing || !moving { motion?.react(to: gesture) }
        dragging = moving
        expiry?.cancel()
        expiry = Task { [weak self] in
            // A lost mouse-up must never leave a magnet behind.
            do { try await Task.sleep(for: moving ? .milliseconds(400) : .milliseconds(280)) } catch { return }
            self?.fade()
        }
    }

    private func fade() {
        dragging = false
        let duration = MarkMotion.reducedOut.duration
        let leave = CABasicAnimation(keyPath: "opacity")
        leave.fromValue = drawing?.presentation()?.opacity ?? 1
        leave.toValue = 0
        leave.duration = duration
        drawing?.opacity = 0
        drawing?.add(leave, forKey: "leave")
        expiry = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(duration)) } catch { return }
            self?.clear()
        }
    }
}
