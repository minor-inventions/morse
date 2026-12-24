import AppKit

/// The overlay's panels, one per display, and the fades its marks share.
extension WorkOverlay {
    func peekHost(for display: Display) -> CALayer? {
        if let hosts { return hosts(display) }
        let panel: NSPanel
        if let existing = peekPanels[display.frame] {
            panel = existing
        } else {
            for (_, old) in peekPanels { old.orderOut(nil) }
            peekPanels = [:]
            panel = OverlayCanvas.makePanel(frame: display.frame)
            peekPanels[display.frame] = panel
        }
        if panel.frame != display.frame { panel.setFrame(display.frame, display: false) }
        panel.sharingType = Self.peekInCaptures ? .readOnly : .none
        if !panel.isVisible { panel.orderFrontRegardless() }
        return panel.contentView?.layer
    }

    /// Debug builds only, for screenshots of the peek as evidence: `MORSE_PEEK_IN_CAPTURES=1`.
    static var peekInCaptures: Bool {
        #if DEBUG
            ProcessInfo.processInfo.environment["MORSE_PEEK_IN_CAPTURES"] == "1"
        #else
            false
        #endif
    }

    func panel(for display: Display) -> NSPanel {
        let panel: NSPanel
        if let existing = panels[display.frame] {
            panel = existing
        } else {
            let current = Set(displays().map(\.frame))
            for (frame, old) in panels where !current.contains(frame) {
                old.orderOut(nil)
                panels[frame] = nil
            }
            panel = OverlayCanvas.makePanel(frame: display.frame)
            panels[display.frame] = panel
        }
        if panel.frame != display.frame { panel.setFrame(display.frame, display: false) }
        // Drive's clicks are checked against the window on top: a panel left out of captures
        // isn't one. Background's light shows in the user's own recordings, like any mark.
        panel.sharingType = mode == .drive ? .none : .readOnly
        return panel
    }

    static func appear(_ layer: CALayer, reduced: Bool) {
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0
        fade.toValue = 1
        fade.duration = reduced ? MarkMotion.reducedIn.duration : MarkMotion.appear.duration
        fade.timingFunction = MarkMotion.appear.curve.mediaTiming
        layer.add(fade, forKey: "appear")
    }

    static func fade(_ layer: CALayer, reduced: Bool, after delay: Double) {
        let leave = CABasicAnimation(keyPath: "opacity")
        leave.fromValue = layer.presentation()?.opacity ?? layer.opacity
        leave.toValue = 0
        leave.duration = reduced ? MarkMotion.reducedOut.duration : MarkMotion.leave.duration
        leave.beginTime = CACurrentMediaTime() + delay
        leave.fillMode = .backwards
        layer.opacity = 0
        layer.add(leave, forKey: "leave")
    }
}
