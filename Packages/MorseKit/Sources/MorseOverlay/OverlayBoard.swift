import AppKit
import QuartzCore

/// The board on screen: one glass panel over the middle of the display the user is working
/// on, shown only while there's a board, and only as tall as what's on it (ADR 0036,
/// docs/design/board.md). Like the marks' overlay, it never takes a click, a key or focus, and
/// sits on every Space. Drawn by `BoardPainter`, redrawn every frame only while something
/// moves; it follows the system's light or dark appearance as it changes.
@MainActor
public final class OverlayBoard: BoardCanvas {
    private var panel: GlassPanel?
    private var view: BoardView?
    /// The front window when the question was asked, in Accessibility coordinates: the board
    /// goes over the middle of its display. Set before each answer; nil uses the main display.
    public var window: CGRect?
    /// A source mark may arrive before the picture, or during a later sentence.
    public var target: CGRect? {
        didSet { if let target { panel?.makeRoom(for: target) } }
    }
    /// Reduce Motion, read when a board opens; a setting for tests.
    var reduceMotion: () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    public init() {}

    public func show(_ layout: BoardLayout) {
        let now = CACurrentMediaTime()
        if let view, view.painter.leaving == nil, view.painter.layout.kind == layout.kind,
            view.painter.starts.count + 1 == layout.steps
        {
            view.painter.layout = layout
            view.painter.starts.append(now)
            view.animate()
            return
        }
        // A new board: whatever was there goes at once.
        clear()
        let reduce = reduceMotion()
        let painter = BoardPainter(
            layout: layout, starts: Array(repeating: now, count: layout.steps), reduceMotion: reduce,
            style: .matching(NSApp.effectiveAppearance))
        let view = BoardView(frame: .zero, painter: painter)
        let panel = GlassPanel(
            over: OverlayCanvas.area(for: window), height: painter.panelHeight(at: now), content: view, avoiding: target
        )
        view.panel = panel
        view.onGone = { [weak self, weak panel] in
            guard let self, let panel, self.panel === panel else { return }
            self.clear()
        }
        panel.enter(reduceMotion: reduce)
        self.panel = panel
        self.view = view
        view.animate()
    }

    public func replay(_ layout: BoardLayout) {
        guard let view, view.painter.leaving == nil else { return }
        view.painter.layout = layout
        view.painter.starts = Array(repeating: CACurrentMediaTime() - 10, count: layout.steps)
        view.animate()
    }

    /// The panel's window on screen while it's open, for the film's live shots.
    public var frameOnScreen: CGRect? { panel?.window.frame }

    public func fade() {
        guard let view, let panel, view.painter.leaving == nil else { return }
        view.painter.leaving = CACurrentMediaTime()
        panel.leave(reduceMotion: view.painter.reduceMotion)
        view.animate()
    }

    public func clear() {
        view?.stop()
        panel?.close()
        panel = nil
        view = nil
    }
}

/// Draws the board, and redraws each frame while it moves.
@MainActor
final class BoardView: NSView {
    var painter: BoardPainter
    var onGone: (() -> Void)?
    weak var panel: GlassPanel?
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

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        painter.style = .matching(effectiveAppearance)
        needsDisplay = true
    }

    @objc private func tick() {
        let now = CACurrentMediaTime()
        panel?.resize(painter.panelHeight(at: now), animated: false)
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
        painter.draw(in: ctx, origin: CGPoint(x: room, y: room), at: CACurrentMediaTime())
    }
}
