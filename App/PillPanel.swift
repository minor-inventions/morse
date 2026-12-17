import AppKit
import MorseCore
import MorseShell
import Observation
import SwiftUI

/// The pill at the bottom center of the screen you're working on. A borderless
/// panel that floats over every app, full-screen ones too, and becomes key only while
/// the card is open to type in, so a paste still lands in the app you were in. `Pill`
/// decides what it shows and where; this only draws it.
@MainActor
final class PillPanel {
    /// What the view draws. Changed only through this class.
    @Observable final class Model {
        /// What's shown, whether the pointer is over it, and the moment after a paste.
        var stage = PillStage()
        /// How the last change moves (docs/design/pill-motion.md).
        var motion = Pill.Motion.of(.none, reduceMotion: false)
        /// Recent voice levels, 0...1, oldest first: seven bars.
        var levels = [Double](repeating: 0, count: 7)
        /// The key to name when hovering, like ⌥Space.
        var key = ""
        /// VoiceOver distinguishes questions from dictation. Both use the same meter.
        var asking = false
        /// The pill's size as drawn, so only it takes clicks.
        @ObservationIgnored var drawn = CGSize.zero {
            // A new size after a state change: re-check whether the pointer is over it.
            didSet { drawnChanged() }
        }
        @ObservationIgnored var drawnChanged: () -> Void = {}
        @ObservationIgnored var click: () -> Void = {}
        @ObservationIgnored var fix: () -> Void = {}
        @ObservationIgnored var dismiss: () -> Void = {}
        /// The assistant's countdown: Cancel, and Now.
        @ObservationIgnored var cancel: () -> Void = {}
        @ObservationIgnored var now: () -> Void = {}
        /// Clicking the idle pill opens the chat, rather than starting dictation.
        var opensChat = false
        /// The chat above the card, oldest first.
        var chat: [Chat.Line] = []
        /// What's written in the card.
        var draft = ""
        /// The keys the card names: the assistant's (hold to say it) and dictation's.
        var assistantKey = ""
        var dictationKey = ""
        @ObservationIgnored var send: (String) -> Void = { _ in }
        @ObservationIgnored var close: () -> Void = {}
    }

    /// Room around the pill for its shadow. The window is this much bigger than
    /// the largest pill, and the pill sits at its bottom center, with room above for the chat.
    static let size = CGSize(width: 520, height: 440)
    /// The pill's own room: tall enough for the card, and for a problem that takes two lines.
    static let room: CGFloat = 100

    private let model = Model()
    private let panel: PillWindow
    var suspended = false {
        didSet {
            guard suspended != oldValue else { return }
            if suspended {
                setHovering(false)
                panel.orderOut(nil)
            } else {
                place()
                panel.orderFrontRegardless()
                pointerMoved()
            }
        }
    }
    /// Left out of screen captures: while Drive mode works, so its real clicks can land under
    /// the pill (`MacWindows.topmost` counts Morse's windows as private, but for those).
    var hiddenFromCaptures = false {
        didSet { panel.sharingType = hiddenFromCaptures ? .none : .readOnly }
    }
    private var observers: [NSObjectProtocol] = []
    private var mouse: [Any] = []
    /// The next change to idle is because the text was just pasted.
    private var landNext = false
    /// Dims the bright mark after a paste.
    private var settling: Task<Void, Never>?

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

    /// The assistant's countdown: Cancel stops the step, Now takes it at once.
    var onCancel: () -> Void {
        get { model.cancel }
        set { model.cancel = newValue }
    }
    var onNow: () -> Void {
        get { model.now }
        set { model.now = newValue }
    }

    /// The card: send what's written, or close it (Esc, its Esc button, or a click elsewhere).
    var onSend: (String) -> Void {
        get { model.send }
        set { model.send = newValue }
    }
    var onClose: () -> Void {
        get { model.close }
        set { model.close = newValue }
    }

    /// Clicking the idle pill opens the chat: hovering says so.
    var opensChat: Bool {
        get { model.opensChat }
        set { if model.opensChat != newValue { model.opensChat = newValue } }
    }

    /// The chat above the card.
    var chat: [Chat.Line] {
        get { model.chat }
        set { if model.chat != newValue { model.chat = newValue } }
    }

    /// The keys the card names.
    func keys(assistant: String, dictation: String) {
        if model.assistantKey != assistant { model.assistantKey = assistant }
        if model.dictationKey != dictation { model.dictationKey = dictation }
    }

    /// ⌥Space while the card is open: the words go into it, after what's there.
    func write(_ text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        let before = model.draft.trimmingCharacters(in: .whitespaces)
        model.draft = before.isEmpty ? text : before + " " + text
    }

    /// Clears the card once its request is sent.
    func clearDraft() { model.draft = "" }

    /// The key that starts and stops hands-free, shown when hovering.
    var key: String {
        get { model.key }
        set { if model.key != newValue { model.key = newValue } }
    }

    /// The listening action for VoiceOver.
    var asking: Bool {
        get { model.asking }
        set { if model.asking != newValue { model.asking = newValue } }
    }

    init() {
        panel = PillWindow(
            contentRect: CGRect(origin: .zero, size: Self.size),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        // Clicks go to whatever is under the panel, except while the pointer is over the pill.
        panel.ignoresMouseEvents = true
        let host = PillHost(rootView: PillView(model: model))
        // Once the pill takes the mouse, pointer moves over it come here instead of
        // to the monitors below, so hover still turns off when the pointer leaves.
        host.onPointer = { [weak self] in self?.pointerMoved() }
        model.drawnChanged = { [weak self] in self?.pointerMoved() }
        panel.contentView = host
        place()
        panel.orderFrontRegardless()

        // Follow the screen you're working on, and the Dock as it moves or hides.
        let center = NotificationCenter.default
        let workspace = NSWorkspace.shared.notificationCenter
        // Delivered on the main queue, so the panel moves before the next frame.
        // The panel lives as long as the app, so observers and monitors are never removed.
        let replace: @Sendable (Notification) -> Void = { [weak self] _ in
            MainActor.assumeIsolated { self?.place() }
        }
        observers = [
            // A click in another app takes the keyboard back: the card closes.
            center.addObserver(
                forName: NSWindow.didResignKeyNotification, object: panel, queue: .main,
                using: { [weak self] _ in
                    MainActor.assumeIsolated {
                        guard let self, self.panel.takesKeys else { return }
                        self.model.close()
                    }
                }),
            center.addObserver(
                forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main, using: replace),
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
                MainActor.assumeIsolated { self?.pointerMoved() }
            })
        {
            mouse.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(
            matching: moves,
            handler: { [weak self] event in
                MainActor.assumeIsolated { self?.pointerMoved() }
                return event
            })
        {
            mouse.append(local)
        }
    }

    func show(_ pill: Pill) {
        let landed = landNext && pill == .idle
        landNext = false
        guard pill != model.stage.pill else { return }
        let wasListening = model.stage.face == .voice
        if pill == .answering || (!wasListening && pill.face(hovering: false) == .voice) {
            model.levels = model.levels.map { _ in 0 }
        }
        var stage = model.stage
        let move = stage.show(pill, landed: landed)
        apply(move, stage)
        if stage.landed { settleLater() }
        place()
        let composing: Bool = if case .chat = pill { true } else { false }
        takeKeys(composing)
        pointerMoved()
    }

    /// The card takes the keyboard while it's open, without making Morse the active app;
    /// closed, the keyboard goes back to the app in front.
    private func takeKeys(_ on: Bool) {
        guard on != panel.takesKeys else { return }
        panel.takesKeys = on
        if on {
            panel.makeKey()
            focusField()
        } else {
            panel.resignKey()
        }
    }

    /// The card's text field takes the keyboard. SwiftUI's focus doesn't reach a field in a
    /// panel that's key while another app stays active, so it's set here, once the card is
    /// in the panel (the next turn of the main loop).
    private func focusField() {
        DispatchQueue.main.async { [panel] in
            guard panel.takesKeys, let field = panel.contentView?.firstSubview(of: NSTextField.self) else { return }
            panel.makeFirstResponder(field)
        }
    }

    /// The text was just pasted: the next change to idle keeps the dark capsule a moment,
    /// with the mark bright, so you see it landed.
    func landed() { landNext = true }

    /// Puts `stage` on screen the way `move` says (docs/design/pill-motion.md).
    private func apply(_ move: Pill.Move, _ stage: PillStage) {
        let motion = Pill.Motion.of(move, reduceMotion: reduceMotion)
        model.motion = motion
        withAnimation(motion.shape?.animation) { model.stage = stage }
    }

    private func settleLater() {
        settling?.cancel()
        settling = Task { [weak self] in
            try? await Task.sleep(for: Pill.landedFor * Self.slowdown)
            guard let self, !Task.isCancelled else { return }
            var stage = model.stage
            let move = stage.settle()
            if move != .none { apply(move, stage) }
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
        var window: NSPanel { panel }
        /// For `MORSE_SNAPSHOTS`: draw the hover state, whatever the pointer does.
        func hover(_ on: Bool) {
            hoverOverride = on ? true : nil
            setHovering(on)
        }
        private var hoverOverride: Bool?
        /// For `MORSE_SNAPSHOT_FILM`: Reduce Motion on or off, whatever the Mac's setting.
        var reduceOverride: Bool?
        /// For `MORSE_SNAPSHOT_FILM`: every animation this many times slower, to look at closely.
        static var slowdown = 1.0
    #else
        static let slowdown = 1.0
    #endif

    private func setHovering(_ on: Bool) {
        var stage = model.stage
        let move = stage.hover(on)
        if move != .none { apply(move, stage) }
    }

    /// The latest voice level, 0...1. The bars scroll left as levels come in.
    func level(_ level: Double) {
        model.levels = Array(model.levels.dropFirst()) + [level]
    }

    /// Bottom center of the screen with keyboard focus, above the Dock.
    private func place() {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        var frame = Pill.frame(size: Self.size, screen: screen.frame, visible: screen.visibleFrame)
        frame.origin.y -= Pill.shadowRoom
        if panel.frame != frame { panel.setFrame(frame, display: true) }
    }

    /// The pill takes the mouse only where it can be clicked: the idle line (to start
    /// talking), hands-free (to finish), a problem, and the assistant's countdown.
    /// Everywhere else, clicks pass through.
    private func pointerMoved() {
        guard !suspended else { return }
        let area = Pill.clickArea(model.stage.pill, panel: panel.frame, drawn: model.drawn)
        let over = area?.contains(NSEvent.mouseLocation) ?? false
        if panel.ignoresMouseEvents == over { panel.ignoresMouseEvents = !over }
        #if DEBUG
            if hoverOverride != nil { return }
        #endif
        setHovering(over)
    }
}

extension NSView {
    /// The first view of `type` below this one, depth first.
    fileprivate func firstSubview<T: NSView>(of type: T.Type) -> T? {
        for view in subviews {
            if let match = view as? T ?? view.firstSubview(of: type) { return match }
        }
        return nil
    }
}

/// The pill's window: never key, but while the card is open.
private final class PillWindow: NSPanel {
    var takesKeys = false
    override var canBecomeKey: Bool { takesKeys }
}

/// Hosts the pill. Takes the first click, so the pill works without Morse being
/// the active app (and without becoming it), and reports pointer moves over the
/// panel even while another app is active.
private final class PillHost<Content: View>: NSHostingView<Content> {
    var onPointer: () -> Void = {}
    private var pointerArea: NSTrackingArea?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        // Only ours: SwiftUI keeps its own tracking areas on this view.
        if let pointerArea { removeTrackingArea(pointerArea) }
        let area = NSTrackingArea(
            rect: .zero, options: [.activeAlways, .inVisibleRect, .mouseMoved, .mouseEnteredAndExited], owner: self)
        addTrackingArea(area)
        pointerArea = area
    }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        onPointer()
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        onPointer()
    }
}

/// Gives the app model a way to open Morse Settings, which only a view can do.
/// Put on the menu bar label, which exists for the app's whole life.
struct OpensSettings: ViewModifier {
    let model: AppModel
    @Environment(\.openWindow) private var openWindow

    func body(content: Content) -> some View {
        content.task { [model, openWindow] in
            model.openSettings = { MainWindow.openSettings(with: openWindow, at: $0) }
            model.openMain = { MainWindow.open(with: openWindow) }
            // The first launch ever: the window opens on the setup screen, once.
            if model.startSetupAtLaunch() { MainWindow.open(with: openWindow, at: .home) }
        }
    }
}
