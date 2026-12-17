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
        @ObservationIgnored var replacingTyping = false
        /// Clicking the idle pill opens the chat, rather than starting dictation.
        var opensChat = false
        /// The chat above the card, oldest first.
        var chat: [Chat.Turn] = []
        var expansion = Chat.Expansion()
        var canExpand: Bool {
            if case .assistant(.confirming) = stage.pill { return false }
            return chat.last?.driving != true
        }
        @ObservationIgnored var typingAreas: [CGRect] = [] {
            didSet { drawnChanged() }
        }
        /// The chat shows: the card is open, or a request sent from it runs.
        var showsChat = false
        /// What's written in the card.
        var draft = ""
        /// The dictation key, named in the mic's tooltip.
        var dictationKey = ""
        @ObservationIgnored var send: (String) -> Void = { _ in }
        /// One of a question's answers, clicked.
        @ObservationIgnored var answer: (String) -> Void = { _ in }
        @ObservationIgnored var close: () -> Void = {}
        @ObservationIgnored var clearChat: () -> Void = {}
        /// The card's mic: dictation into the card, hands-free.
        @ObservationIgnored var dictate: () -> Void = {}
    }

    /// Room around the pill for its shadow. The window is this much bigger than
    /// the largest pill, and the pill sits at its bottom center, with room above for the chat.
    static let size = CGSize(width: 520, height: 500)
    /// The pill's own room: tall enough for the card, and for a problem that takes two lines.
    static let room: CGFloat = 112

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
    var onAnswer: (String) -> Void {
        get { model.answer }
        set { model.answer = newValue }
    }
    var onClose: () -> Void {
        get { model.close }
        set { model.close = newValue }
    }
    /// The card's Clear: the chat's history goes, on this Mac.
    var onClearChat: () -> Void {
        get { model.clearChat }
        set { model.clearChat = newValue }
    }

    /// Clicking the idle pill opens the chat: hovering says so.
    var opensChat: Bool {
        get { model.opensChat }
        set { if model.opensChat != newValue { model.opensChat = newValue } }
    }

    /// The chat above the card.
    var chat: [Chat.Turn] {
        get { model.chat }
        set {
            guard model.chat != newValue else { return }
            model.expansion.update(from: model.chat, to: newValue)
            model.chat = newValue
        }
    }
    var showsChat: Bool {
        get { model.showsChat }
        set {
            guard model.showsChat != newValue else { return }
            model.showsChat = newValue
            if !newValue {
                model.typingAreas = []
                chat = []
            }
        }
    }

    /// The dictation key, for the mic's tooltip.
    var dictationKey: String {
        get { model.dictationKey }
        set { if model.dictationKey != newValue { model.dictationKey = newValue } }
    }

    /// The card's mic: starts and finishes dictating into the card.
    var onDictate: () -> Void {
        get { model.dictate }
        set { model.dictate = newValue }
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
        if model.canExpand, case .assistant(.confirming) = pill {
            model.replacingTyping = model.showsChat && !model.typingAreas.isEmpty && !panel.ignoresMouseEvents
        }
        let wasListening = model.stage.face == .voice
        if !wasListening && pill.face(hovering: false) == .voice {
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
            field.isAutomaticTextCompletionEnabled = false  // else macOS opens its AutoFill panel under the card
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
        func expandForSnapshot(_ step: Chat.StepID?) { model.expansion = Chat.Expansion(open: step) }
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

    /// Take clicks only on the active pill or the visible part of a cut typing step.
    private func pointerMoved() {
        guard !suspended else { return }
        let area = Pill.clickArea(model.stage.pill, panel: panel.frame, drawn: model.drawn)
        let mouse = NSEvent.mouseLocation
        var over = area?.contains(mouse) ?? false
        if model.showsChat, model.canExpand, case .assistant = model.stage.pill {
            let point = CGPoint(
                x: mouse.x - panel.frame.midX + ChatCardGlass.width / 2,
                y: panel.frame.minY + Pill.shadowRoom + CardInset.chatHeight - mouse.y)
            let viewport = CGRect(x: 0, y: 0, width: ChatCardGlass.width, height: CardInset.chatHeight)
            if viewport.contains(point), model.typingAreas.contains(where: { $0.contains(point) }) { over = true }
        }
        if panel.ignoresMouseEvents == over { panel.ignoresMouseEvents = !over }
        #if DEBUG
            if hoverOverride != nil { return }
        #endif
        setHovering(over)
    }
}
