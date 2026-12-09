import AppKit
import MorseCore
import QuartzCore

/// The board's and the canvas's panel on screen (docs/design/board.md): Liquid Glass with the
/// desktop showing through (`NSGlassEffectView`; before macOS 26, the closest material), a soft
/// shadow, 26 pt corners. Always 744 pt wide; only as tall as what's on it, growing down from
/// a fixed top, so nothing already drawn moves. What's drawn goes in `content`, a flipped view
/// over the whole window, laid out in window points with the panel's top-left at `origin`.
///
/// Like the marks' overlay (ADR 0028) the window never takes a click, a key or focus and sits
/// on every Space. The glass follows the system appearance on its own.
@MainActor
final class GlassPanel {
    let window: NSPanel
    /// Where the panel's top-left sits in the window's flipped coordinates.
    let origin = CGPoint(x: BoardStyle.shadowRoom, y: BoardStyle.shadowRoom)
    private let root: FlippedView
    private let shadow: NSView
    private let glass: NSView
    private var resting: CGRect
    private(set) var height: CGFloat

    /// A panel `height` tall at first, its largest size centred a little above the middle of
    /// `area` (a screen's visible frame), clear of the pill at the bottom.
    init(over area: CGRect, height: CGFloat, content: NSView) {
        let room = BoardStyle.shadowRoom
        let full = BoardStyle.morse.size
        let size = CGSize(width: full.width + 2 * room, height: full.height + 2 * room)
        resting = CGRect(
            x: (area.midX - size.width / 2).rounded(),
            y: (area.midY - size.height / 2 + area.height * 0.04).rounded(), width: size.width, height: size.height)
        self.height = height
        window = OverlayCanvas.makePanel(frame: resting)
        root = FlippedView(frame: CGRect(origin: .zero, size: size))
        shadow = NSView()
        shadow.wantsLayer = true
        shadow.layer?.shadowColor = .black
        shadow.layer?.shadowOffset = CGSize(width: 0, height: -12)
        shadow.layer?.shadowRadius = 22
        shadow.layer?.shadowOpacity = 0.22
        glass = Self.makeGlass()
        root.addSubview(shadow)
        root.addSubview(glass)
        content.frame = root.bounds
        content.autoresizingMask = [.width, .height]
        root.addSubview(content)
        window.contentView = root
        place(height)
    }

    /// The panel's rect in the window's flipped coordinates.
    var rect: CGRect { CGRect(origin: origin, size: CGSize(width: BoardStyle.morse.size.width, height: height)) }

    /// Grows or shrinks to `height`, on the view curve, or at once.
    func resize(_ height: CGFloat, animated: Bool) {
        guard height != self.height else { return }
        self.height = height
        guard animated else { return place(height) }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = BoardMotion.view.duration
            context.timingFunction = BoardMotion.view.curve.mediaTiming
            context.allowsImplicitAnimation = true
            place(height)
        }
    }

    /// Fades in rising a little, on the marks' ease-out; with Reduce Motion, only fades.
    func enter(reduceMotion: Bool) {
        window.alphaValue = 0
        if !reduceMotion { window.setFrame(resting.offsetBy(dx: 0, dy: -BoardMotion.rise), display: false) }
        window.orderFrontRegardless()
        let timing = reduceMotion ? BoardMotion.reducedIn : BoardMotion.panelIn
        NSAnimationContext.runAnimationGroup { context in
            context.duration = timing.duration
            context.timingFunction = timing.curve.mediaTiming
            window.animator().alphaValue = 1
            if !reduceMotion { window.animator().setFrame(resting, display: true) }
        }
    }

    /// Leaves the way it came, quicker.
    func leave(reduceMotion: Bool) {
        let timing = reduceMotion ? BoardMotion.reducedOut : BoardMotion.panelOut
        NSAnimationContext.runAnimationGroup { context in
            context.duration = timing.duration
            context.timingFunction = timing.curve.mediaTiming
            window.animator().alphaValue = 0
            if !reduceMotion {
                window.animator().setFrame(resting.offsetBy(dx: 0, dy: -BoardMotion.rise), display: true)
            }
        }
    }

    func close() { window.orderOut(nil) }

    private func place(_ height: CGFloat) {
        let panel = rect
        glass.frame = panel
        shadow.frame = panel
        let shape = CGPath(
            roundedRect: CGRect(origin: .zero, size: panel.size), cornerWidth: BoardStyle.corner,
            cornerHeight: BoardStyle.corner, transform: nil)
        shadow.layer?.shadowPath = shape
        // Only round the panel: under the glass it would darken what shows through.
        let mask = CAShapeLayer()
        let outside = CGMutablePath()
        outside.addRect(CGRect(origin: .zero, size: panel.size).insetBy(dx: -80, dy: -80))
        outside.addPath(shape)
        mask.path = outside
        mask.fillRule = .evenOdd
        shadow.layer?.mask = mask
    }

    private static func makeGlass() -> NSView {
        if #available(macOS 26.0, *) {
            let glass = NSGlassEffectView()
            glass.cornerRadius = BoardStyle.corner
            return glass
        }
        let material = NSVisualEffectView()
        material.material = .popover
        material.blendingMode = .behindWindow
        material.state = .active
        material.wantsLayer = true
        material.layer?.cornerRadius = BoardStyle.corner
        material.layer?.masksToBounds = true
        return material
    }
}

final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

extension Pill.Curve {
    /// The same curve for CSS.
    var css: String { "cubic-bezier(\(x1), \(y1), \(x2), \(y2))" }
}

extension OverlayCanvas {
    /// The visible frame of the display `window` (Accessibility coordinates) is on, else the
    /// main display's.
    @MainActor static func area(for window: CGRect?) -> CGRect {
        let screens = NSScreen.screens
        let displays = screens.map { Display(frame: $0.frame, scale: $0.backingScaleFactor) }
        let screen = window.flatMap { ScreenGeometry.display(for: $0, in: displays) }.map { screens[$0] }
        return (screen ?? NSScreen.main)?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
    }
}
