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
    static let chatShadowRoom: CGFloat = 112
    static let size = CGSize(width: 640, height: 500 + chatShadowRoom)
    /// As wide as a face can be.
    static let faceWidth: CGFloat = 500
    /// The pill's own room: tall enough for the card, and for a problem that takes two lines.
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
                bottom.hide()
            } else {
                place()
                pointerMoved()
            }
        }
    }
    /// Left out of screen captures: while Drive mode works, so its real clicks can land under
    /// the pill (`MacWindows.topmost` counts Morse's windows as private, but for those).
    var hiddenFromCaptures = false {
        didSet {
            for window in [bottom.window, notch?.window] {
                window?.sharingType = hiddenFromCaptures ? .none : .readOnly
            }
        }
    }
    private var observers: [NSObjectProtocol] = []
    /// Looks how long since any input, to put the idle Morse to sleep and wake it.
    private var idleCheck: Task<Void, Never>?
    private var mouse: [Any] = []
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

    /// The assistant's countdown: cancel the step or take it immediately.
    var onCancel: () -> Void {
        get { model.cancel }
        set { model.cancel = newValue }
    }
    var onNow: () -> Void {
        get { model.now }
        set { model.now = newValue }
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
        model.revealCaret = { [weak self] in
            guard let self, model.composing, let editor = shown.firstResponder as? NSTextView,
                editor.string == model.draft, !editor.hasMarkedText(), editor.selectedRange().length == 0
            else { return }
            editor.revealComposerCaret(expanded: model.composerGrowth > 0)
        }
        if AppDefaults.launch.acceptsInput {
            model.pointerInWindow = { [weak self] in
                guard let window = self?.shown else { return (.zero, 0) }
                return (window.mouseLocationOutsideOfEventStream, window.frame.height)
            }
            model.drawnChanged = pointer
        }
        place()

        guard AppDefaults.launch.acceptsInput else { return }
        // Follow the screen you're working on, and the Dock as it moves or hides.
        let center = NotificationCenter.default
        let workspace = NSWorkspace.shared.notificationCenter
        // Delivered on the main queue, so the panel moves before the next frame.
        // The panel lives as long as the app, so observers and monitors are never removed.
        let replace: @Sendable (Notification) -> Void = { [weak self] _ in
            MainActor.assumeIsolated { self?.follow() }
        }
        presentation = NSApp.observe(\.currentSystemPresentationOptions) { [weak self] _, _ in
            Task { @MainActor in self?.follow() }
        }
        // A click in another app takes the keyboard back: the card closes.
        let closes: @Sendable (Notification) -> Void = { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.shown.takesKeys else { return }
                self.model.close()
            }
        }
        observers = [bottom.window, notch?.window].compactMap(\.self).map { window in
            center.addObserver(
                forName: NSWindow.didResignKeyNotification, object: window, queue: .main, using: closes)
        }
        // The idle Morse sleeps while the screen is locked. Names only: nothing else is read.
        let locks = DistributedNotificationCenter.default()
        for (name, on) in [("com.apple.screenIsLocked", true), ("com.apple.screenIsUnlocked", false)] {
            observers.append(
                locks.addObserver(forName: Notification.Name(name), object: nil, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.screenLocked(on) }
                })
        }
        #if DEBUG
            // `MORSE_IDLE_SLEEP=8`: asleep after 8 seconds, to see it without waiting.
            if let after = ProcessInfo.processInfo.environment["MORSE_IDLE_SLEEP"].flatMap(TimeInterval.init) {
                model.idle.sleepAfter = after
            }
        #endif
        watchIdle()
        observers += [
            center.addObserver(
                forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main, using: replace),
            // A new choice in Settings shows at once.
            center.addObserver(
                forName: UserDefaults.didChangeNotification, object: AppDefaults.shared, queue: .main,
                using: { [weak self] _ in MainActor.assumeIsolated { self?.place() } }),
            workspace.addObserver(
                forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main, using: replace),
            workspace.addObserver(
                forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main, using: replace),
        ]

        // Hover: where the pointer is, from mouse moves over any app. Watching the
        // pointer's position needs no permission; nothing about it is kept.
        let moves: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged]
        if let global = NSEvent.addGlobalMonitorForEvents(
            matching: moves,
            handler: { [weak self] _ in
                MainActor.assumeIsolated { self?.pointerMoved(arriving: true) }
            })
        {
            mouse.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(
            matching: moves,
            handler: { [weak self] event in
                MainActor.assumeIsolated { self?.pointerMoved(arriving: true) }
                return event
            })
        {
            mouse.append(local)
        }
    }

    func show(_ pill: Pill, progress: Pill? = nil, replyTo: UUID? = nil) {
        let landed = landNext && pill == .idle
        landNext = false
        if AppDefaults.launch.acceptsInput, model.canExpand, case .assistant(.confirming) = progress ?? pill {
            model.replacingTyping = overTypingStep(NSEvent.mouseLocation)
        }
        if model.progress != progress { model.progress = progress }
        if model.replyTo != replyTo { model.replyTo = replyTo }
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
        shown.takeKeys(model.composing)
        pointerMoved()
    }

    /// The text was just pasted: the next change to idle keeps the dark capsule a moment,
    /// with the mark bright, so you see it landed.
    func landed() { landNext = true }

    /// Puts `stage` on screen the way `move` says (docs/design/pill-motion.md).
    private func apply(_ move: Pill.Move, _ stage: PillStage) {
        // PillView animates the change. A separate animation transaction here can render
        // the new chat turns with the preceding stage and leave the composer hidden.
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

    private var reduceMotion: Bool {
        #if DEBUG
            if let reduceOverride { return reduceOverride }
        #endif
        return NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    #if DEBUG
        /// For `MORSE_SNAPSHOTS`: the panel, to capture it.
        var window: NSPanel { bottom.window }
        func expandForSnapshot(_ step: Chat.StepID?) { model.expansion = Chat.Expansion(open: step) }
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
            set { model.reduceOverride = newValue }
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
        let busy = NotchFace(model.stage, chat: model.showsChat).holdsPlace
        let before = shown
        if let notch,
            case .top(let housing) = placement.update(
                position, on: PillScreen(screen), of: NSScreen.screens.map(PillScreen.init), busy: busy)
        {
            if !model.atTop { model.atTop = true }
            bottom.hide()
            let options = NSApp.currentSystemPresentationOptions
            notch.place(
                housing.presented(
                    fullScreen: options.contains(.fullScreen) || options.contains(.hideMenuBar),
                    desktop: NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.finder"))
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
        // It changed places, as when the notch's lid closes: the keyboard and the pointer come along.
        before.takeKeys(false)
        shown.takeKeys(model.composing)
        pointerMoved()
    }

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
        aimEyes(mouse, moved: moved)
        let inside = model.atTop ? notch?.clickArea?.contains(mouse) == true : bottom.contains(mouse)
        let over = inside || overTypingStep(mouse)
        if model.atTop, notch?.face?.opens == true {
            // The tab accepts a click immediately. Only expansion waits for a dwell.
            if notch?.showsTab == true, shown.ignoresMouseEvents == inside, AppDefaults.launch.acceptsInput {
                shown.ignoresMouseEvents = !inside
            }
            return arrive(over && NSEvent.pressedMouseButtons == 0 ? mouse : nil, moved: moved)
        }
        arriving?.cancel()
        if AppDefaults.launch.acceptsInput, shown.ignoresMouseEvents == over { shown.ignoresMouseEvents = !over }
        #if DEBUG
            if hoverOverride != nil { return }
        #endif
        setHovering(over)
    }

    /// The idle Morse's eyes follow a pointer near its tab. A move is input, so it wakes it;
    /// anything else that looks again only aims the eyes.
    private func aimEyes(_ mouse: CGPoint, moved: Bool) {
        guard moved || !model.idle.asleep else { return }
        let head = model.atTop ? notch?.idleHead : nil
        changeIdle { idle in
            guard let head else { return idle.look(at: nil, head: .zero) }
            return idle.look(at: mouse, head: head)
        }
    }

    /// Changes the idle Morse, and only tells the view when what it draws changed.
    private func changeIdle(_ change: (inout IdleMorse) -> Bool) {
        var idle = model.idle
        let reduced = reduceMotion
        let changed = change(&idle) || idle.reduceMotion != reduced
        idle.reduceMotion = reduced
        if changed { model.idle = idle }
    }

    private func screenLocked(_ on: Bool) {
        changeIdle { $0.lock(on, at: ProcessInfo.processInfo.systemUptime) }
        watchIdle()
    }

    /// Asleep after `IdleMorse.Tuning.sleepAfter` without input: one look when that time could
    /// be up, and four a second while asleep, to wake at the first input. Only how long since
    /// the last input, of any kind, is read; never what it was.
    private func watchIdle() {
        idleCheck?.cancel()
        idleCheck = Task { [weak self] in
            while !Task.isCancelled {
                guard let wait = self?.checkIdle() else { return }
                do { try await Task.sleep(for: .seconds(wait)) } catch { return }
            }
        }
    }

    private func checkIdle() -> TimeInterval {
        let any = CGEventType(rawValue: ~0) ?? .null
        let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: any)
        changeIdle { $0.check(idleFor: idle, at: ProcessInfo.processInfo.systemUptime) }
        return model.idle.nextCheck(idleFor: idle)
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

    /// A cut typing step takes a click to unfold, and a countdown that takes its place
    /// must not get that click.
    private func overTypingStep(_ mouse: CGPoint) -> Bool {
        guard model.showsChat, model.canExpand, !model.typingAreas.isEmpty,
            let transcript = model.atTop ? notch?.transcript : bottom.transcript, transcript.contains(mouse)
        else { return false }
        let point = CGPoint(x: mouse.x - transcript.minX, y: transcript.maxY - mouse.y)
        return model.typingAreas.contains { $0.contains(point) }
    }
}
