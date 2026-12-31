import AppKit
import MorseCore
import MorseShell
import SwiftUI

/// What Morse shows while you work, floating over every app. It keeps the state both of its
/// windows draw and shows one of them: the notch (`NotchPanel`) or the bottom pill
/// (`BottomPill`). `PillPlacement` decides which, `Pill` what's in it.
@MainActor
final class PillPanel {
    /// The light goes on below the pill. Keep that strip click-through,
    /// including where it overlaps the Dock.
    static let lightRoom: CGFloat = 112
    static let size = CGSize(width: 640, height: 500 + lightRoom)
    /// As wide as a face can be.
    static let faceWidth: CGFloat = 500
    /// The pill's own room: tall enough for a problem that takes two lines.
    static let room: CGFloat = 170

    let model = Model()
    private let bottom: BottomPill
    /// Nil in pictures of the pill.
    private let notch: NotchPanel?
    private var placement = PillPlacement()
    /// Waits for a pointer on the resting notch to stop, and where it last was.
    private var arriving: Task<Void, Never>?
    private var arrived: CGPoint?
    private var hoverCheck: Task<Void, Never>?
    private var presentation: NSKeyValueObservation?
    private var following: Task<Void, Never>?
    var suspended = false {
        didSet {
            guard suspended != oldValue else { return }
            if suspended {
                setHovering(false)
                notch?.hide(now: true)
                bottom.hide(now: true)
            } else {
                place()
                pointerMoved()
            }
        }
    }
    /// Left out of screen captures.
    var hiddenFromCaptures = false {
        didSet {
            for window in [bottom.window, notch?.window] {
                window?.sharingType = hiddenFromCaptures ? .none : .readOnly
            }
        }
    }
    private var observers: [NSObjectProtocol] = []
    /// Looks how long since any input, to put the idle Morse to sleep and wake it.
    var idleCheck: Task<Void, Never>?
    /// Listening for the pointer's first move, or looking where it is while it moves.
    private var mouse: [Any] = []
    private var watch = PointerWatch()
    private var looks: Timer?
    /// The next change to idle is because the text was just pasted.
    private var landNext = false
    /// Dims the bright mark after a paste.
    private var settling: Task<Void, Never>?

    /// It shows in the notch, or at the top of a screen without one.
    var atTop: Bool { model.atTop }
    private var shown: PlaceWindow { model.atTop ? notch?.window ?? bottom.window : bottom.window }

    /// Clicking the pill: start talking hands-free, or finish.
    var onClick: () -> Void {
        get { model.click }
        set { model.click = newValue }
    }

    /// A problem's fix button, and its ✕.
    var onFix: () -> Void {
        get { model.fix }
        set { model.fix = newValue }
    }
    var onDismiss: () -> Void {
        get { model.dismiss }
        set { model.dismiss = newValue }
    }

    /// The key that starts and stops hands-free, shown when hovering.
    var key: String {
        get { model.key }
        set { if model.key != newValue { model.key = newValue } }
    }

    init() {
        bottom = BottomPill(model: model)
        var pointer: () -> Void = {}
        notch =
            !AppDefaults.snapshotting || AppDefaults.staging
            ? NotchPanel(model: model, onPointer: { pointer() }) : nil
        pointer = { [weak self] in self?.pointerMoved() }
        guard AppDefaults.launch.showsPill, !AppDefaults.startupCheck else { return }
        bottom.load(onPointer: pointer)
        if AppDefaults.launch.acceptsInput {
            model.drawnChanged = pointer
        }
        place()

        guard AppDefaults.launch.acceptsInput else { return }
        // Follow the screen you're working on, and the Dock as it moves or hides.
        let center = NotificationCenter.default
        let workspace = NSWorkspace.shared.notificationCenter
        // Delivered on the main queue, so the panel moves before the next frame.
        // The panel lives as long as the app, so observers are never removed.
        let replace: @Sendable (Notification) -> Void = { [weak self] _ in
            MainActor.assumeIsolated { self?.follow() }
        }
        presentation = NSApp.observe(\.currentSystemPresentationOptions) { [weak self] _, _ in
            Task { @MainActor in self?.follow() }
        }
        observers = watchIdle()
        observers += [
            workspace.addObserver(
                forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main
            ) { [weak self] _ in MainActor.assumeIsolated { self?.changeIdle { _ in } } },
            center.addObserver(
                forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main, using: replace),
            // A new choice in Settings shows at once.
            AppDefaults.shared.onChange { [weak self] in self?.place() },
            workspace.addObserver(
                forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main, using: replace),
            workspace.addObserver(
                forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main, using: replace),
        ]

        listen()
    }

    /// Hover: where the pointer is, from the first mouse move over any app. Watching the
    /// pointer's position needs no permission; nothing about it is kept.
    private func listen() {
        let moves: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged]
        let global = NSEvent.addGlobalMonitorForEvents(
            matching: moves,
            handler: { [weak self] _ in
                MainActor.assumeIsolated { self?.watchPointer() }
            })
        let local = NSEvent.addLocalMonitorForEvents(
            matching: moves,
            handler: { [weak self] event in
                MainActor.assumeIsolated { self?.watchPointer() }
                return event
            })
        mouse = [global, local].compactMap { $0 }
    }

    /// The pointer moves: look where it is until it stops (`PointerWatch`), with no
    /// event for each move.
    private func watchPointer() {
        guard !watch.looking else { return }
        for monitor in mouse { NSEvent.removeMonitor(monitor) }
        mouse = []
        watch.start(NSEvent.mouseLocation, at: CACurrentMediaTime())
        let looks = Timer(timeInterval: 1 / PointerWatch.rate, repeats: true) { [weak self] timer in
            guard let self else { return timer.invalidate() }
            MainActor.assumeIsolated { self.look() }
        }
        // Common modes: also while a menu is open or something is dragged.
        RunLoop.main.add(looks, forMode: .common)
        self.looks = looks
        pointerMoved(arriving: true)
    }

    private func look() {
        let pointer = NSEvent.mouseLocation
        switch watch.look(pointer, at: CACurrentMediaTime()) {
        case .moved: pointerMoved(arriving: true)
        case .still: break
        case .done:
            looks?.invalidate()
            looks = nil
            listen()
            // A move may have come between the look and listening again.
            if NSEvent.mouseLocation != pointer { watchPointer() }
        }
    }

    func show(_ pill: Pill) {
        let landed = landNext && pill == .idle
        landNext = false
        guard pill != model.stage.pill else { return }
        if !model.stage.pill.hears && pill.hears {
            model.levels = model.levels.map { _ in 0 }
        }
        // A take, a hint or anything else to show is Morse at work: awake.
        if pill != .idle { changeIdle { $0.wake() } }
        var stage = model.stage
        let move = stage.show(pill, landed: landed)
        apply(move, stage)
        if stage.landed { settleLater() }
        place()
        guard AppDefaults.launch.acceptsInput else { return }
        pointerMoved()
    }

    /// The text was just pasted: the next change to idle keeps the dark capsule a moment,
    /// with the mark bright, so you see it landed.
    func landed() { landNext = true }

    /// Puts `stage` on screen the way `move` says (docs/design/pill-motion.md).
    private func apply(_ move: Pill.Move, _ stage: PillStage) {
        // PillView animates the change.
        model.motion = Pill.Motion.of(move, reduceMotion: reduceMotion)
        model.stage = stage
        hoverCheck?.cancel()
        hoverCheck = nil
        guard tracksPointer, stage.hovering else { return }
        // A move can be lost crossing apps or displays. Check only while expanded.
        hoverCheck = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
                guard let self, !self.suspended, self.model.stage.hovering else { return }
                self.pointerMoved()
            }
        }
    }

    private func settleLater() {
        settling?.cancel()
        settling = Task { [weak self] in
            try? await Task.sleep(for: Pill.landedFor * Self.slowdown)
            guard let self, !Task.isCancelled else { return }
            var stage = model.stage
            let move = stage.settle()
            guard move != .none else { return }
            apply(move, stage)
            place()
        }
    }

    #if DEBUG
        /// For `MORSE_SNAPSHOTS`: the panel, to capture it.
        var window: NSPanel { bottom.window }
        /// For `MORSE_SNAPSHOTS`: draw the hover state, whatever the pointer does.
        func hover(_ on: Bool) {
            hoverOverride = on ? true : nil
            setHovering(on)
        }
        private var hoverOverride: Bool?
        /// Drive the same hit test and missed-event recovery without moving the Mac's pointer.
        var snapshotPointer: CGPoint?
        func sampleSnapshotPointer() {
            guard snapshotPointer != nil else { return }
            pointerMoved(arriving: true)
        }
        var reduceOverride: Bool? {
            get { model.reduceOverride }
            set { model.reduceOverride = newValue; changeIdle { _ in } }
        }
        /// For `MORSE_SNAPSHOT_FILM`: every animation this many times slower, to look at closely.
        static var slowdown = 1.0
    #else
        static let slowdown = 1.0
    #endif

    private func setHovering(_ on: Bool) {
        var stage = model.stage
        let move = stage.hover(on)
        guard move != .none else { return }
        apply(move, stage)
        if model.atTop { place() }
    }

    /// The latest voice level, 0...1. The bars scroll left as levels come in.
    func level(_ level: Double) {
        model.levels = Array(model.levels.dropFirst()) + [level]
    }

    /// Shows it in the notch or at the bottom, on the screen with keyboard focus.
    private func place() {
        guard !suspended, let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        let busy = NotchFace(model.stage).holdsPlace
        let before = shown
        if let notch,
            case .top(let housing) = placement.update(
                position, on: PillScreen(screen), of: NSScreen.screens.map(PillScreen.init), busy: busy)
        {
            if !model.atTop { model.atTop = true }
            bottom.hide()
            notch.follow(housing)
        } else {
            if model.atTop { model.atTop = false }
            notch?.hide()
            bottom.show(on: screen)
        }
        guard AppDefaults.launch.acceptsInput else { return }
        guard shown !== before else {
            if model.atTop ? notch?.face == .resting : model.stage.hovering { pointerMoved() }
            return
        }
        // It changed places, as when the notch's lid closes: the pointer comes along.
        pointerMoved()
    }

    /// What's shown changed size without a new state: place it again.
    func refit() { place() }

    /// macOS can name the old screen until the app's window has the keyboard: look again then.
    private func follow() {
        place()
        following?.cancel()
        following = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(300)) } catch { return }
            self?.place()
        }
    }

    private var position: PillPosition {
        AppDefaults.shared.string(forKey: PillPosition.key).flatMap(PillPosition.init) ?? .automatic
    }

    private var tracksPointer: Bool {
        #if DEBUG
            if snapshotPointer != nil { return true }
        #endif
        return AppDefaults.launch.acceptsInput
    }

    /// Only what's drawn takes clicks; they reach the app underneath everywhere else.
    /// `arriving`: the pointer itself moved, rather than something under it.
    private func pointerMoved(arriving moved: Bool = false) {
        guard tracksPointer, !suspended else { return }
        #if DEBUG
            let mouse = snapshotPointer ?? NSEvent.mouseLocation
        #else
            let mouse = NSEvent.mouseLocation
        #endif
        if model.atTop, notch?.approach(mouse) == true { place() }
        if model.atTop, let target = notch?.openingTarget {
            aimEyes(mouse, head: target.head, moved: moved)
            let inside = target.area.contains(mouse)
            if target.clicks, shown.ignoresMouseEvents == inside, AppDefaults.launch.acceptsInput {
                shown.ignoresMouseEvents = !inside
            }
            return arrive(inside && NSEvent.pressedMouseButtons == 0 ? mouse : nil, moved: moved)
        }
        aimEyes(mouse, head: nil, moved: moved)
        let inside = model.atTop ? notch?.clickArea?.contains(mouse) == true : bottom.contains(mouse)
        arriving?.cancel()
        if AppDefaults.launch.acceptsInput, shown.ignoresMouseEvents == inside { shown.ignoresMouseEvents = !inside }
        #if DEBUG
            if hoverOverride != nil { return }
        #endif
        setHovering(inside)
    }

    /// The resting notch is the camera, on the way to the menu bar's icons, so it opens only
    /// for a pointer that stops on it.
    private func arrive(_ mouse: CGPoint?, moved: Bool) {
        guard let mouse else {
            arriving?.cancel()
            arrived = nil
            return
        }
        guard moved else { return }
        if let arrived, hypot(mouse.x - arrived.x, mouse.y - arrived.y) < 4 { return }
        arrived = mouse
        arriving?.cancel()
        arriving = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(140))
            guard let self, !Task.isCancelled else { return }
            arrived = nil
            guard !suspended, model.atTop, notch?.face?.opens == true,
                notch?.clickArea?.contains(NSEvent.mouseLocation) == true
            else { return }
            setHovering(true)
            pointerMoved()
        }
    }
}
