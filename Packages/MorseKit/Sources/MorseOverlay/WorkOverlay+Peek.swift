import AppKit

/// One picture of the window for the peek: an IOSurface from the app's capture, or an image
/// in the stills. Held only by the peek's layer.
public struct PeekFrame: @unchecked Sendable {
    // @unchecked: made and used on the main thread (the feed delivers there); its contents,
    // an IOSurface or a CGImage, are only read, never changed, once the frame exists.
    public let contents: AnyObject
    public init(_ contents: AnyObject) { self.contents = contents }
}

/// A running capture of one window for the peek. `stop()` ends it at once.
@MainActor public protocol PeekFeed: AnyObject {
    func stop()
}

/// Starts a capture of window `id` of `pid` at `pixels`, sending each frame to `show`;
/// nil when it can't. The app supplies ScreenCaptureKit's (`WindowFeed`); with none, no peek.
public typealias PeekSource =
    @MainActor (_ id: Int, _ pid: Int32, _ pixels: CGSize, _ show: @escaping @MainActor @Sendable (PeekFrame) -> Void)
    ->
    PeekFeed?

extension WorkOverlay {
    /// The live peek (C): a small card in the screen's bottom-right corner showing the window
    /// Morse works in, live, with the companion cursor on it, while that window is hidden.
    @MainActor final class Peek {
        let display: Display
        let window: Int
        let card = CALayer()
        let picture = CALayer()
        let edge = CAShapeLayer()
        let header: CALayer
        /// Window-local points (`PeekArea.local`), scaled onto the picture.
        let cursorHost = CALayer()
        let cursor: CompanionCursor
        var size: CGSize
        var feed: PeekFeed?
        /// A frame has arrived: the card shows only once it has something to show.
        var shown = false

        init(display: Display, window: Int, size: CGSize, app: String?, style: MarkStyle, plain: Bool) {
            self.display = display
            self.window = window
            self.size = size
            header = WorkOverlay.peekHeader(app: app, style: style, scale: display.scale)
            cursor = CompanionCursor(style: style, scale: display.scale)
            for layer in [card, picture, edge, header, cursorHost, cursor.root] as [CALayer] {
                layer.actions = CompanionCursor.still
                layer.contentsScale = display.scale
            }
            card.backgroundColor = plain ? style.capsule : style.capsule.copy(alpha: 0.94)
            card.cornerRadius = PeekArea.corner
            card.borderColor = plain ? style.halo.copy(alpha: 1) : style.halo
            card.borderWidth = 1
            if !plain {
                card.shadowColor = CGColor(gray: 0, alpha: 1)
                card.shadowOpacity = 0.4
                card.shadowRadius = 20
                card.shadowOffset = CGSize(width: 0, height: -8)
            }
            picture.contentsGravity = .resizeAspect
            picture.backgroundColor = CGColor(gray: 0, alpha: 1)
            picture.cornerRadius = 8
            picture.masksToBounds = true
            picture.minificationFilter = .trilinear
            edge.fillColor = nil
            edge.strokeColor = style.ink
            edge.lineWidth = WorkArea.line
            cursorHost.masksToBounds = true
            cursorHost.addSublayer(cursor.root)
            for layer in [picture, cursorHost, edge, header] { card.addSublayer(layer) }
            card.opacity = 0
        }

        /// Lays the card out for a window of `size` on `screen` (local points).
        func layout(on screen: CGRect) {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            card.frame = PeekArea.card(for: size, on: screen)
            card.shadowPath = CGPath(
                roundedRect: card.bounds, cornerWidth: PeekArea.corner, cornerHeight: PeekArea.corner, transform: nil)
            let view = PeekArea.picture(for: size, in: card.bounds.size)
            picture.frame = view
            cursorHost.frame = view
            cursorHost.cornerRadius = 8
            let scale = size.width > 0 ? view.width / size.width : 1
            // Scaled from the picture's corner, not its middle where a layer's transforms pivot.
            let pivot = CGPoint(x: view.width / 2, y: view.height / 2)
            cursorHost.sublayerTransform = CATransform3DScale(
                CATransform3DMakeTranslation((scale - 1) * pivot.x, (scale - 1) * pivot.y, 0), scale, scale, 1)
            // The face at one size, however small the picture.
            let face = PeekArea.cursorSize / max(scale, 0.01)
            cursor.root.sublayerTransform = CATransform3DMakeScale(face, face, 1)
            let outline = view.insetBy(dx: -WorkArea.line / 2, dy: -WorkArea.line / 2)
            edge.path = DrawnMark.roundedRect(outline, radius: 8 + WorkArea.line / 2)
            header.frame.origin = CGPoint(
                x: PeekArea.pad + 4, y: view.maxY + (PeekArea.header - header.bounds.height) / 2)
            CATransaction.commit()
        }
    }

    /// The face, "Working in Mail" (the app's own name), and quietly how to stop: the lit
    /// window's tab, as a heading.
    static func peekHeader(app: String?, style: MarkStyle, scale: CGFloat) -> CALayer {
        let header = CALayer()
        let height: CGFloat = 20
        let name = app.map { "Working in \($0)" } ?? "Morse is working here"
        let words = NSMutableAttributedString(
            string: name,
            attributes: [
                .font: MorseTypeface.font(size: 12, weight: .semibold),
                .foregroundColor: NSColor(cgColor: style.words) ?? .white,
            ])
        words.append(
            NSAttributedString(
                string: "  ·  esc esc to stop",
                attributes: [
                    .font: MorseTypeface.font(size: 12, weight: .regular),
                    .foregroundColor: NSColor(cgColor: style.quietWords) ?? .white,
                ]))
        let faceWidth: CGFloat = 27 * 0.75
        let room = PeekArea.picture.width - faceWidth - 7 - 8
        let size = words.size()
        header.bounds = CGRect(x: 0, y: 0, width: faceWidth + 7 + min(ceil(size.width) + 1, room), height: height)
        let art = CursorArt(
            plan: CursorPlan(
                tool: .compact, tip: .zero, hand: .zero, face: CGPoint(x: faceWidth / 2, y: height / 2),
                out: CGVector(dx: 0, dy: 0)), style: style, scale: scale)
        let face = art.face()
        face.setAffineTransform(CGAffineTransform(scaleX: 0.75, y: 0.75))
        header.addSublayer(face)
        let label = CATextLayer()
        label.string = words
        label.truncationMode = .end
        label.contentsScale = scale
        label.frame = CGRect(
            x: faceWidth + 7, y: (height - ceil(size.height)) / 2, width: min(ceil(size.width) + 1, room),
            height: ceil(size.height))
        header.addSublayer(label)
        for layer in [header, face, label] as [CALayer] { layer.actions = CompanionCursor.still }
        return header
    }

    // MARK: - Opening and closing

    /// Each refresh: whether the window is hidden, counted over a few refreshes, opens or
    /// closes the peek. Never while a password field is in the window or has focus.
    func updatePeek(_ now: TrackedWindow?) {
        guard mode == .background, peekSource != nil, let target, let id = target.id,
            let frame = now?.frame ?? peekFrame,
            !peekBlocked
        else { return closePeek() }
        let all = displays()
        let screens = all.map { display -> CGRect in
            let height = ScreenGeometry.main(all)?.frame.height ?? 0
            return CGRect(
                x: display.frame.minX, y: height - display.frame.maxY, width: display.frame.width,
                height: display.frame.height)
        }
        // Window-local, so it moves with the window.
        let spot = peekPlan.map { plan in
            PeekArea.global(CGRect(x: plan.0.tip.x - 3, y: plan.0.tip.y - 3, width: 6, height: 6), in: frame)
        }
        let hidden = PeekArea.hidden(now, cursor: spot, screens: screens)
        // Counted only as far as it matters, so a long stretch either way turns quickly.
        peekVotes =
            hidden ? min(max(1, peekVotes + 1), PeekArea.openAfter) : max(min(-1, peekVotes - 1), -PeekArea.closeAfter)
        if peek == nil, peekVotes >= PeekArea.openAfter {
            openPeek(window: id, pid: target.pid, frame: frame)
        } else if peek != nil, peekVotes <= -PeekArea.closeAfter {
            closePeek()
        } else if let peek, peek.size != frame.size {
            peek.size = frame.size
            if let screen = peekScreen(peek.display) { peek.layout(on: screen) }
        }
    }

    private func peekScreen(_ display: Display) -> CGRect? {
        let bounds = CGRect(origin: .zero, size: display.frame.size)
        return NSScreen.screens.first { $0.frame == display.frame }
            .map { $0.visibleFrame.offsetBy(dx: -display.frame.minX, dy: -display.frame.minY) } ?? bounds
    }

    private func openPeek(window id: Int, pid: Int32, frame: CGRect) {
        guard let peekSource else { return }
        let all = displays()
        guard let display = ScreenGeometry.display(for: frame, in: all).map({ all[$0] }) ?? ScreenGeometry.main(all),
            let host = peekHost(for: display), let screen = peekScreen(display)
        else { return }
        let app = appName(pid)
        let peek = Peek(display: display, window: id, size: frame.size, app: app, style: style, plain: plainLook())
        peek.layout(on: screen)
        host.addSublayer(peek.card)
        self.peek = peek
        if let plan = peekPlan { peek.cursor.go(to: plan.0, gaze: plan.1, reduced: true) }
        let pixels = CGSize(
            width: peek.picture.bounds.width * display.scale, height: peek.picture.bounds.height * display.scale)
        let token = generation
        peek.feed = peekSource(id, pid, pixels) { [weak self, weak peek] frame in
            guard let self, let peek, self.peek === peek, self.generation == token else { return }
            self.show(frame, in: peek)
        }
    }

    private func show(_ frame: PeekFrame, in peek: Peek) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        peek.picture.contents = frame.contents
        CATransaction.commit()
        guard !peek.shown else { return }
        peek.shown = true
        peek.card.opacity = 1
        let reduced = reduceMotion()
        Self.appear(peek.card, reduced: reduced)
        guard !reduced else { return }
        // Grows a little from the corner it sits in, as the pill's marks do: never pulses.
        let grow = CABasicAnimation(keyPath: "transform.scale")
        grow.fromValue = MarkMotion.startScale
        grow.toValue = 1
        grow.duration = MarkMotion.appear.duration
        grow.timingFunction = MarkMotion.appear.curve.mediaTiming
        peek.card.add(grow, forKey: "grow")
    }

    /// The capture stops now; the card fades with its last frame, then lets it go.
    func closePeek(fading: Bool = true) {
        peekVotes = min(peekVotes, 0)
        guard let peek else { return }
        self.peek = nil
        peek.feed?.stop()
        peek.feed = nil
        guard fading, peek.shown else {
            peek.picture.contents = nil
            peek.card.removeFromSuperlayer()
            return
        }
        let reduced = reduceMotion()
        Self.fade(peek.card, reduced: reduced, after: 0)
        let gone = (reduced ? MarkMotion.reducedOut.duration : MarkMotion.leave.duration) + 0.05
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(gone))
            peek.picture.contents = nil
            peek.card.removeFromSuperlayer()
        }
    }

    /// The cursor on the peek follows the lit one: the same step, in the window's own points.
    func drawPeek(_ step: Step, window: CGRect) {
        guard !step.password else {
            peekPlan = nil
            peek?.cursor.hide()
            return
        }
        let reference = step.window ?? window
        let bounds = CGRect(origin: .zero, size: reference.size)
        guard
            let next = Self.companion(
                for: step, local: { PeekArea.local($0, in: reference) }, bounds: bounds, current: peekPlan?.0)
        else { return }
        peekPlan = next
        guard let peek else { return }
        let reduced = reduceMotion()
        let from = peek.cursor.plan?.tip
        peek.cursor.go(to: next.0, gaze: next.1, reduced: reduced)
        guard step.kind == .click, let point = step.point else { return }
        let arrive = reduced ? 0 : from.map { CompanionPlan.travel(from: $0, to: next.0.tip) } ?? 0
        if !reduced { peek.cursor.nod(after: arrive) }
        let spot =
            step.control == nil ? PeekArea.local(CGRect(origin: point, size: .zero), in: reference).origin : next.0.tip
        CompanionCursor.ripple(
            at: spot, on: peek.cursorHost, style: style, scale: peek.display.scale, reduced: reduced, after: arrive)
    }
}
