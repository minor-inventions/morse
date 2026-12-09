import AppKit
import QuartzCore

/// The board on screen: one borderless panel over the middle of the display the user is
/// working on, shown only while there's a board (ADR 0036). Like the marks' overlay, it never
/// takes a click, a key or focus, and sits on every Space. Drawn by `BoardPainter`, redrawn
/// every frame only while something moves.
@MainActor
public final class OverlayBoard: BoardCanvas {
    private var panel: NSPanel?
    private var view: BoardView?
    /// The front window when the question was asked, in Accessibility coordinates: the board
    /// goes over the middle of its display. Set before each answer; nil uses the main display.
    public var window: CGRect?
    private let style: BoardStyle
    /// Reduce Motion, read when a board opens; a setting for tests.
    var reduceMotion: () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    public init(style: BoardStyle = .morse) {
        self.style = style
    }

    public func show(_ layout: BoardLayout) {
        let now = CACurrentMediaTime()
        if let view, view.painter.leaving == nil, view.painter.layout.kind == layout.kind,
            view.painter.starts.count < layout.steps
        {
            view.painter.layout = layout
            view.painter.starts.append(now)
            view.animate()
            return
        }
        // A new board: whatever was there goes at once.
        clear()
        let room = BoardStyle.shadowRoom
        let size = CGSize(width: style.size.width + 2 * room, height: style.size.height + 2 * room)
        let screens = NSScreen.screens
        let displays = screens.map { Display(frame: $0.frame, scale: $0.backingScaleFactor) }
        let screen = window.flatMap { ScreenGeometry.display(for: $0, in: displays) }.map { screens[$0] }
        let area = (screen ?? NSScreen.main)?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        // A little above the middle, clear of the pill at the bottom.
        let frame = CGRect(
            x: area.midX - size.width / 2, y: area.midY - size.height / 2 + area.height * 0.04, width: size.width,
            height: size.height)
        let panel = OverlayCanvas.makePanel(frame: frame)
        let view = BoardView(
            frame: CGRect(origin: .zero, size: size),
            painter: BoardPainter(
                layout: layout, starts: Array(repeating: now, count: layout.steps), reduceMotion: reduceMotion(),
                style: style))
        view.onGone = { [weak self, weak panel] in
            guard let self, let panel, self.panel === panel else { return }
            self.clear()
        }
        panel.contentView = view
        panel.orderFrontRegardless()
        self.panel = panel
        self.view = view
        view.animate()
    }

    public func fade() {
        guard let view, view.painter.leaving == nil else { return }
        view.painter.leaving = CACurrentMediaTime()
        view.animate()
    }

    public func clear() {
        view?.stop()
        panel?.orderOut(nil)
        panel = nil
        view = nil
    }
}

/// Draws the board, and redraws each frame while it moves.
@MainActor
final class BoardView: NSView {
    var painter: BoardPainter
    var onGone: (() -> Void)?
    private var link: CADisplayLink?

    init(frame: CGRect, painter: BoardPainter) {
        self.painter = painter
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = .clear
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    override var isFlipped: Bool { true }

    func animate() {
        needsDisplay = true
        guard link == nil else { return }
        let link = displayLink(target: self, selector: #selector(tick))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    func stop() {
        link?.invalidate()
        link = nil
    }

    @objc private func tick() {
        let now = CACurrentMediaTime()
        needsDisplay = true
        if painter.gone(at: now) {
            stop()
            onGone?()
        } else if !painter.moving(at: now) {
            stop()
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.clear(bounds)
        let room = BoardStyle.shadowRoom
        painter.draw(in: ctx, frame: bounds.insetBy(dx: room, dy: room), at: CACurrentMediaTime())
    }
}
