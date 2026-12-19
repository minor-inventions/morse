import AppKit
import QuartzCore

/// The overlay: one transparent panel per display, shown only while there are marks.
/// It never takes a
/// click, a key or focus, sits above full-screen apps and on every Space, and is seen by
/// the user's own screenshots and screen sharing like anything else on screen. Morse's
/// own pictures (`ScreenFrame`) leave Morse's windows out, so never this.
@MainActor
public final class OverlayCanvas: Canvas {
    private var panels: [CGRect: NSPanel] = [:]
    private var drawn: [DrawnMark] = []
    /// Marks on their way out: a stop removes these at once too.
    private var going: [ObjectIdentifier: DrawnMark] = [:]
    private let style: MarkStyle
    /// Reduce Motion, read when each mark is drawn; a setting for tests and the film.
    var reduceMotion: () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    public init(style: MarkStyle = .morse) {
        self.style = style
    }

    public func draw(_ marks: [Placed]) {
        // A replacement in the same Guide stage takes over the visible face.
        // Other marks (including confirmations) retain their normal exit.
        let previous =
            drawn.count == 1 && drawn[0].placed.assisted && marks.count == 1 && marks[0].assisted
            ? drawn[0] : nil
        if previous == nil { leave(drawn) }
        drawn = []
        let screens = NSScreen.screens
        let displays = screens.map { Display(frame: $0.frame, scale: $0.backingScaleFactor) }
        for placed in marks {
            guard let index = ScreenGeometry.display(for: placed.rect, in: displays) else { continue }
            let display = displays[index]
            let panel = panel(for: display)
            guard let host = panel.contentView?.layer else { continue }
            let bounds = CGRect(origin: .zero, size: display.frame.size)
            let local = ScreenGeometry.local(placed.rect, on: display, displays: displays)
            let avoid = placed.avoid.map { ScreenGeometry.local($0, on: display, displays: displays) }
            let mark = DrawnMark(placed, at: local, in: bounds, avoid: avoid, style: style, scale: display.scale)
            host.addSublayer(mark.root)
            let origin = previous?.root.superlayer === host ? previous?.companion?.center : nil
            mark.animateIn(reduceMotion: reduceMotion(), from: origin)
            drawn.append(mark)
            panel.orderFrontRegardless()
        }
        if let previous {
            previous.root.removeFromSuperlayer()
            hideEmptyPanels()
        }
    }

    public func fade() {
        leave(drawn)
        drawn = []
    }

    public func clear() {
        for mark in drawn + going.values { mark.root.removeFromSuperlayer() }
        drawn = []
        going = [:]
        hideEmptyPanels()
    }

    private func leave(_ marks: [DrawnMark]) {
        for mark in marks {
            let id = ObjectIdentifier(mark)
            going[id] = mark
            mark.animateOut(reduceMotion: reduceMotion()) { [weak self] in
                guard let self, self.going.removeValue(forKey: id) != nil else { return }
                mark.root.removeFromSuperlayer()
                self.hideEmptyPanels()
            }
        }
    }

    /// Panels with nothing left in them go off screen, so the overlay is nothing at rest.
    private func hideEmptyPanels() {
        for panel in panels.values where panel.contentView?.layer?.sublayers?.isEmpty ?? true {
            panel.orderOut(nil)
        }
    }

    func panel(for display: Display) -> NSPanel {
        if let panel = panels[display.frame] {
            // macOS may have moved it while its display was away.
            if panel.frame != display.frame { panel.setFrame(display.frame, display: false) }
            return panel
        }
        // Displays changed: panels for ones that are gone go too.
        let current = Set(NSScreen.screens.map(\.frame))
        for (frame, panel) in panels where !current.contains(frame) {
            panel.orderOut(nil)
            panels[frame] = nil
        }
        let panel = Self.makePanel(frame: display.frame)
        panels[display.frame] = panel
        return panel
    }

    /// A panel that can't be clicked, focused or picked with ⌘-Tab or Mission Control.
    public static func makePanel(frame: CGRect) -> NSPanel {
        let panel = OverlayPanel(
            contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.animationBehavior = .none
        let view = NSView(frame: CGRect(origin: .zero, size: frame.size))
        view.wantsLayer = true
        panel.contentView = view
        panel.setFrame(frame, display: false)
        return panel
    }
}

/// Never key, never main: typing and focus stay in the app the user is in.
final class OverlayPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}
