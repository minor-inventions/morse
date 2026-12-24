import AppKit

/// Shows where Do mode is working (docs/design/marks.md, "The Do cursor").
///
/// Background mode: the window Morse acts in is lit (a still warm edge, a pale halo, a soft
/// glow and a tab above it saying so), and the companion cursor works inside it beside the
/// user's own pointer. The light follows the window and stays on between steps; windows in
/// front of it cover it as they cover the window. When the window is hidden (mostly covered,
/// the cursor's spot covered, or off screen), a live peek of it opens in the screen's
/// bottom-right corner with the cursor on it (`PeekArea`), and closes when it's back in sight.
///
/// Drive mode: a still warm edge round each display, and the other windows dimmed, while Morse
/// has the real pointer. Drive's own click feedback stays `DriveCursor`.
///
/// Nothing pulses. Nothing is drawn on or near a password field. The panels take no input,
/// and Morse's own pictures leave them out with the rest of Morse's windows.
@MainActor
public final class WorkOverlay {
    public enum Mode: Sendable { case background, drive }
    public enum Ending: Sendable {
        /// One blink, then it fades.
        case done
        /// It fades where it was.
        case stopped
    }

    /// One step, in Accessibility's global points (top-left origin).
    public struct Step: Sendable, Equatable {
        public enum Kind: Sendable, Equatable { case point, click, type, scroll, wait }
        public var kind: Kind
        public var point: CGPoint?
        public var control: CGRect?
        /// Where the caret is, for typing.
        public var caret: CGRect?
        public var pid: Int32?
        public var window: CGRect?
        public var secrets: [CGRect]
        public var others: [CGRect]
        /// The field with focus is a password field: no cursor at all.
        public var password: Bool

        public init(
            _ kind: Kind, point: CGPoint? = nil, control: CGRect? = nil, caret: CGRect? = nil, pid: Int32? = nil,
            window: CGRect? = nil, secrets: [CGRect] = [], others: [CGRect] = [], password: Bool = false
        ) {
            self.kind = kind
            self.point = point
            self.control = control
            self.caret = caret
            self.pid = pid
            self.window = window
            self.secrets = secrets
            self.others = others
            self.password = password
        }
    }

    let style: MarkStyle
    private let windows: @MainActor () -> [WindowList.Entry]
    let displays: @MainActor () -> [Display]
    private let every: Duration
    /// Reduce Motion, and Increase Contrast or Reduce Transparency (solid, glow-free).
    var reduceMotion: () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    var plainLook: () -> Bool = {
        NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
            || NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
    }

    private(set) var mode: Mode?
    private var panels: [CGRect: NSPanel] = [:]
    /// The peek's own panels: kept out of every capture, so a window the user hid never
    /// reaches their screen shares or recordings through it.
    private var peekPanels: [CGRect: NSPanel] = [:]
    /// The app's capture for the peek. Nil: no peek, the lit window only.
    public var peekSource: PeekSource?
    /// The name the peek's heading gives the app, read on the Mac and kept there.
    var appName: (Int32) -> String? = { NSRunningApplication(processIdentifier: $0)?.localizedName }
    var peek: Peek?
    /// Where the peek's cursor is, in window-local points, kept while the peek is closed.
    var peekPlan: (CompanionPlan, CompanionPlan.Gaze)?
    /// Hidden refreshes in a row (positive) or in sight (negative).
    var peekVotes = 0
    /// A password field is in the window or has focus: nothing is captured.
    var peekBlocked = false
    /// The window's last frame from a step, for a window that isn't on screen.
    var peekFrame: CGRect?
    /// Tests draw into plain layers instead of panels on screen.
    var hosts: ((Display) -> CALayer)?
    /// The lit window and the cursor, on the display showing the window.
    private(set) var lit: Lit?
    private(set) var target: (pid: Int32, frame: CGRect?, id: Int?)?
    private(set) var tracked: TrackedWindow?
    /// The last step, and the cursor's tip on screen when it was drawn: the cursor moves with its window.
    private var last: (step: Step, frame: CGRect)?
    private var secrets: [CGRect] = []
    private var watching: Task<Void, Never>?
    private var idle: Task<Void, Never>?
    var drive: [CGRect: CALayer] = [:]
    private(set) var generation = 0

    public init(
        style: MarkStyle = .morse, windows: @escaping @MainActor () -> [WindowList.Entry] = WindowList.now,
        displays: @escaping @MainActor () -> [Display] = {
            NSScreen.screens.map { Display(frame: $0.frame, scale: $0.backingScaleFactor) }
        }, every: Duration = .milliseconds(100)
    ) {
        self.style = style
        self.windows = windows
        self.displays = displays
        self.every = every
    }

    /// A run starts. Nothing shows until its first step: an answer in words leaves the screen alone.
    public func begin(_ mode: Mode) {
        if self.mode == mode { return }
        clear()
        self.mode = mode
    }

    /// A step is about to happen: the cursor goes there alongside it, never ahead of it.
    public func act(_ step: Step) {
        guard let mode else { return }
        idle?.cancel()
        var step = step
        let landing = step.point.flatMap { point in
            step.kind == .type || step.kind == .wait || step.control != nil
                ? nil : WindowList.landing(point, outside: step.window, in: windows())
        }
        if let landing {
            // Planned on another window: that one's controls no longer place the cursor.
            (step.pid, step.window, step.others) = (landing.pid, landing.frame, [])
        }
        secrets = step.secrets
        if let landing, target?.id != landing.id {
            target = (landing.pid, landing.frame, landing.id)
            tracked = nil
        } else if landing == nil, let pid = step.pid,
            target?.pid != pid || !WindowList.close(target?.frame ?? .null, step.window ?? .null)
        {
            target = (pid, step.window, nil)
            tracked = nil
        }
        if mode == .drive {
            if drive.isEmpty { showTakeover() }
            if let window = step.window { dimAround(window) }
            return
        }
        if let window = step.window { peekFrame = window }
        peekBlocked =
            step.password
            || (step.window ?? peekFrame).map { window in step.secrets.contains { $0.intersects(window) } } ?? false
        if peekBlocked { closePeek(fading: false) }
        if let window = tracked?.frame ?? step.window ?? peekFrame { drawPeek(step, window: window) }
        if watching == nil { watch() }
        refresh()
        guard let lit, let tracked else { return }
        draw(step, in: lit, window: tracked.frame)
        last = (step, tracked.frame)
        let settle = CompanionMotion.longestTravel + CompanionMotion.nod
        idle = Task { [weak self] in
            do { try await Task.sleep(for: CompanionMotion.idle + .seconds(settle)) } catch { return }
            self?.waiting()
        }
    }

    /// Waiting for the screen or the planner: the eyes look up and it holds still.
    public func waiting() {
        if let cursor = peek?.cursor, cursor.plan != nil { cursor.look(.up, reduced: reduceMotion()) }
        guard let cursor = lit?.cursor, cursor.plan != nil else { return }
        cursor.look(.up, reduced: reduceMotion())
    }

    /// The run is over: the cursor blinks once if it's done and fades where it is; the light
    /// and the takeover leave with it.
    public func end(_ ending: Ending) {
        guard mode != nil else { return }
        mode = nil
        // The capture stops first, before any fade.
        closePeek()
        idle?.cancel()
        watching?.cancel()
        watching = nil
        generation += 1
        let token = generation
        let reduced = reduceMotion()
        let after: Double = ending == .done && !reduced ? CompanionMotion.blink + 0.16 : 0
        if let lit {
            if ending == .done && lit.cursor.plan != nil { lit.cursor.blink() }
            lit.cursor.fade(reduced: reduced, after: after) {}
            Self.fade(lit.light, reduced: reduced, after: after)
        }
        for layer in drive.values { Self.fade(layer, reduced: reduced, after: 0) }
        let gone = after + max(MarkMotion.leave.duration, MarkMotion.reducedOut.duration) + 0.05
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(gone))
            guard let self, self.generation == token else { return }
            self.clear()
        }
    }

    /// Everything gone, now: a new request, Esc, quitting.
    public func clear() {
        generation += 1
        mode = nil
        closePeek(fading: false)
        peekPlan = nil
        peekFrame = nil
        peekBlocked = false
        peekVotes = 0
        idle?.cancel()
        watching?.cancel()
        watching = nil
        lit?.light.removeFromSuperlayer()
        lit?.cursorHost.removeFromSuperlayer()
        lit = nil
        for layer in drive.values { layer.removeFromSuperlayer() }
        drive = [:]
        target = nil
        tracked = nil
        last = nil
        for panel in panels.values { panel.orderOut(nil) }
        for panel in peekPanels.values { panel.orderOut(nil) }
    }

    // MARK: - Background: the lit window

    /// Reads the window list `every` 100 ms while lit: the light follows a moved window and
    /// is covered by windows in front, without waiting for the next step.
    private func watch() {
        watching = Task { [weak self, every] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: every) } catch { return }
                self?.refresh()
            }
        }
    }

    /// Where the window is now, and what covers it; the light redrawn only when that changed.
    func refresh() {
        guard mode == .background, let target else { return }
        let list = windows()
        // Once found, the window stays the one: minimised or on another Space it goes dark
        // and comes back, never swapped for a sibling. Only a step's new target changes it.
        let id = target.id ?? WindowList.find(pid: target.pid, frame: target.frame, in: list)
        self.target?.id = id
        let now = id.flatMap { WindowList.track($0, in: list) }
        updatePeek(now)
        guard now != tracked || lit?.shown != now || lit?.secrets != secrets else { return }
        let moved = tracked.map { now?.frame.origin != $0.frame.origin } ?? false
        tracked = now
        guard let now else { return hideLight() }
        let all = displays()
        guard let index = ScreenGeometry.display(for: now.frame, in: all) else { return hideLight() }
        let display = all[index]
        if lit?.display != display {
            lit?.light.removeFromSuperlayer()
            lit?.cursorHost.removeFromSuperlayer()
            lit = Lit(display: display, style: style, plain: plainLook())
        }
        guard let lit, let host = host(for: display) else { return }
        if lit.light.superlayer !== host {
            host.addSublayer(lit.light)
            host.addSublayer(lit.cursorHost)
        }
        layout(lit, window: now, displays: all)
        if moved, let last, last.frame.size == now.frame.size, lit.cursor.plan != nil {
            // The window moved: the cursor moves with it, without travelling.
            draw(last.step, in: lit, window: now.frame, travel: false)
        }
    }

    func host(for display: Display) -> CALayer? {
        if let hosts { return hosts(display) }
        let panel = panel(for: display)
        if !panel.isVisible { panel.orderFrontRegardless() }
        return panel.contentView?.layer
    }

    private func layout(_ lit: Lit, window: TrackedWindow, displays: [Display]) {
        let display = lit.display
        func local(_ rect: CGRect) -> CGRect { ScreenGeometry.local(rect, on: display, displays: displays) }
        let frame = local(window.frame)
        let bounds = CGRect(origin: .zero, size: display.frame.size)
        let covers = window.covers.map(local)
        let corner = WorkArea.corner
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for layer in [lit.light, lit.mask, lit.cursorHost, lit.cursorMask] as [CALayer] { layer.frame = bounds }
        let edge = WorkArea.edge(around: frame)
        lit.edge.path = DrawnMark.roundedRect(edge, radius: corner + WorkArea.line / 2)
        let haloRect = frame.insetBy(dx: -(WorkArea.line + WorkArea.halo / 2), dy: -(WorkArea.line + WorkArea.halo / 2))
        lit.halo.path = DrawnMark.roundedRect(haloRect, radius: corner + WorkArea.line + WorkArea.halo / 2)
        lit.glow.frame = bounds
        lit.glow.mask?.frame = bounds
        let lip = WorkArea.line + WorkArea.halo
        let source = DrawnMark.roundedRect(frame.insetBy(dx: -lip, dy: -lip), radius: corner + lip)
        lit.glow.path = source
        let outside = CGMutablePath()
        outside.addRect(bounds)
        outside.addPath(source)
        (lit.glow.mask as? CAShapeLayer)?.path = outside
        // The tab sits over the window's edge or above it: under the menu bar, never over it.
        let screen =
            NSScreen.screens.first { $0.frame == display.frame }
            .map { $0.visibleFrame.offsetBy(dx: -display.frame.minX, dy: -display.frame.minY) } ?? bounds
        lit.tab.frame = WorkArea.tab(lit.tab.bounds.size, for: frame, on: screen)
        let light = WorkArea.visible(frame.insetBy(dx: -48, dy: -48).union(lit.tab.frame), minus: covers)
        let visible = CGMutablePath()
        for piece in light { visible.addRect(piece) }
        lit.mask.path = visible
        let inside = CGMutablePath()
        for piece in WorkArea.visible(frame.intersection(bounds), minus: covers) { inside.addRect(piece) }
        lit.cursorMask.path = inside
        lit.tab.isHidden = !WorkArea.clear(lit.tab.frame, of: covers)
        lit.edgeAllowed = WorkArea.edgeAllowed(around: window.frame, secrets: secrets)
        lit.secrets = secrets
        CATransaction.commit()
        let wasShown = lit.shown != nil && lit.light.opacity > 0
        lit.shown = window
        if lit.edgeAllowed, !wasShown {
            lit.light.opacity = 1
            Self.appear(lit.light, reduced: reduceMotion())
        } else if !lit.edgeAllowed {
            lit.light.opacity = 0
        }
    }

    private func hideLight() {
        guard let lit else { return }
        lit.shown = nil
        Self.fade(lit.light, reduced: reduceMotion(), after: 0)
        lit.cursor.hide()
    }

    private func draw(_ step: Step, in lit: Lit, window: CGRect, travel: Bool = true) {
        let all = displays()
        let display = lit.display
        func local(_ rect: CGRect) -> CGRect { ScreenGeometry.local(rect, on: display, displays: all) }
        // A step planned on an older frame of the same window moves with it.
        let shift = last.map { CGVector(dx: window.minX - $0.frame.minX, dy: window.minY - $0.frame.minY) } ?? .zero
        let offset = travel ? .zero : shift
        func moved(_ rect: CGRect) -> CGRect { rect.offsetBy(dx: offset.dx, dy: offset.dy) }
        let frame = local(window)
        let bounds = frame.intersection(CGRect(origin: .zero, size: display.frame.size))
        let secrets = step.secrets.map { local(moved($0)) }
        guard !step.password else { return lit.cursor.hide() }
        guard
            let (plan, gaze) = Self.companion(
                for: step, local: { local(moved($0)) }, bounds: bounds, current: lit.cursor.plan)
        else { return }
        guard WorkArea.cursorAllowed(plan.frame, secrets: secrets) else { return lit.cursor.hide() }
        let reduced = reduceMotion()
        let from = lit.cursor.plan?.tip
        lit.cursor.go(to: plan, gaze: gaze, reduced: reduced, jump: !travel)
        guard travel, step.kind == .click, let point = step.point else { return }
        let arrive = reduced ? 0 : from.map { CompanionPlan.travel(from: $0, to: plan.tip) } ?? 0
        if !reduced { lit.cursor.nod(after: arrive) }
        // From the click's exact point, clipped like the cursor where a window covers it.
        let spot = local(CGRect(origin: point, size: .zero)).origin
        CompanionCursor.ripple(
            at: spot, on: lit.cursorHost, style: style, scale: display.scale, reduced: reduced, after: arrive)
    }

    /// Where the cursor goes for `step` and where it looks: in the points `local` converts
    /// Accessibility's into, inside `bounds`, from `current`. Nil when the step has nowhere to go.
    static func companion(
        for step: Step, local: (CGRect) -> CGRect, bounds: CGRect, current: CompanionPlan?
    ) -> (CompanionPlan, CompanionPlan.Gaze)? {
        switch step.kind {
        case .type:
            // A named field may not be the focused one: the caret counts only inside it.
            if let caret = step.caret,
                step.control.map({ $0.insetBy(dx: -4, dy: -4).contains(CGPoint(x: caret.midX, y: caret.midY)) })
                    ?? true
            {
                return (.parked(beside: local(caret), in: bounds, avoiding: []), .down)
            } else if let control = step.control {
                return (.at(.zero, control: local(control), in: bounds), .down)
            } else if let current {
                return (current, .down)
            }
            return nil
        case .wait:
            return current.map { ($0, .up) }
        case .point, .click, .scroll:
            guard let point = step.point else { return nil }
            let spot = local(CGRect(origin: point, size: .zero))
            let target = step.control.map(local)
            let avoid = Placement(window: nil, others: step.others.map(local))
                .avoid(target ?? CGRect(x: spot.minX - 5, y: spot.minY - 5, width: 10, height: 10))
            return (.at(spot.origin, control: target, in: bounds, avoiding: avoid), .ahead)
        }
    }

    // MARK: - Panels and fades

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

    private func panel(for display: Display) -> NSPanel {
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
