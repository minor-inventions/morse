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
        @ObservationIgnored var endLive: () -> Void = {}
        @ObservationIgnored var fix: () -> Void = {}
        @ObservationIgnored var dismiss: () -> Void = {}
        @ObservationIgnored var cancel: () -> Void = {}
        @ObservationIgnored var now: () -> Void = {}
        @ObservationIgnored var pointerInWindow: () -> CGPoint = { .zero }
        @ObservationIgnored var replacingTyping = false
        var reduceOverride: Bool?
        /// Clicking the idle pill opens the chat, rather than starting dictation.
        var opensChat = false
        /// The chat above the card, oldest first.
        var chat: [Chat.Turn] = []
        var canvas: VisualPanel?
        var expansion = Chat.Expansion()
        var canExpand: Bool {
            if case .assistant(.confirming) = chatPill { return false }
            return chat.last?.driving != true
        }
        @ObservationIgnored var typingAreas: [CGRect] = [] {
            didSet { drawnChanged() }
        }
        /// The chat shows: the card is open, or a request sent from it runs.
        var showsChat: Bool {
            get { chatOrigin != nil }
            set { chatOrigin = newValue ? stage : nil }
        }
        /// Keep the hover tint and material when the field takes focus.
        private(set) var chatOrigin: PillStage?
        /// What's written in the card.
        var editor = Chat.Draft()
        var replyTo: UUID?
        var progress: Pill?
        var chatPill: Pill { progress ?? stage.pill }
        var draft: String {
            get { editor.text }
            set { editor.edit(newValue, during: replyTo) }
        }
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

    /// The chat casts a longer shadow below the pill. Keep that strip click-through,
    /// including where it overlaps the Dock.
    private static let chatShadowRoom: CGFloat = 64
    static let size = CGSize(width: 520, height: 500 + chatShadowRoom)
    private var contentFrame: CGRect {
        panel.frame.divided(atDistance: Self.chatShadowRoom, from: .minYEdge).remainder
    }
    /// The pill's own room: tall enough for the card, and for a problem that takes two lines.
    static let room: CGFloat = 112

    let model = Model()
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

    var onEndLive: () -> Void {
        get { model.endLive }
        set { model.endLive = newValue }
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
        guard AppDefaults.launch.showsPill, !AppDefaults.startupCheck else { return }
        // Clicks go to whatever is under the panel, except while the pointer is over the pill.
        panel.ignoresMouseEvents = true
        let host = PillHost(rootView: PillView(model: model).padding(.bottom, Self.chatShadowRoom))
        // The host tracks moves over the pill while the panel takes clicks.
        if AppDefaults.launch.acceptsInput {
            host.onPointer = { [weak self] in self?.pointerMoved() }
            model.pointerInWindow = { [weak panel] in panel?.mouseLocationOutsideOfEventStream ?? .zero }
            model.drawnChanged = { [weak self] in self?.pointerMoved() }
        }
        panel.contentView = host
        place()
        panel.orderFrontRegardless()

        guard AppDefaults.launch.acceptsInput else { return }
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

    func show(_ pill: Pill, progress: Pill? = nil, replyTo: UUID? = nil) {
        let landed = landNext && pill == .idle
        landNext = false
        if AppDefaults.launch.acceptsInput, model.canExpand, case .assistant(.confirming) = progress ?? pill {
            model.replacingTyping = overTypingStep(NSEvent.mouseLocation)
        }
        if model.progress != progress { model.progress = progress }
        if model.replyTo != replyTo { model.replyTo = replyTo }
        guard pill != model.stage.pill else { return }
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
        guard AppDefaults.launch.acceptsInput else { return }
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
        // PillView animates the change. A separate animation transaction here can render
        // the new chat turns with the preceding stage and leave the composer hidden.
        model.motion = Pill.Motion.of(move, reduceMotion: reduceMotion)
        model.stage = stage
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
        frame.origin.y -= Pill.shadowRoom + Self.chatShadowRoom
        if panel.frame != frame { panel.setFrame(frame, display: true) }
    }

    /// The whole panel accepts clicks while composing. Only a click over a cut step
    /// needs protection when a countdown takes its place.
    private func overTypingStep(_ mouse: CGPoint) -> Bool {
        guard model.showsChat, model.canExpand, !model.typingAreas.isEmpty else { return false }
        let inset: CGFloat
        switch model.stage.pill {
        case .chat: inset = model.drawn.height + Look.Space.x4
        case .assistant: inset = 0
        default: return false
        }
        let point = CGPoint(
            x: mouse.x - panel.frame.midX + ChatCardGlass.width / 2,
            y: contentFrame.minY + Pill.shadowRoom + inset + CardInset.chatHeight - mouse.y)
        let viewport = CGRect(x: 0, y: 0, width: ChatCardGlass.width, height: CardInset.chatHeight)
        return viewport.contains(point) && model.typingAreas.contains { $0.contains(point) }
    }

    /// Take clicks only on the active pill or the visible part of a cut typing step.
    private func pointerMoved() {
        guard AppDefaults.launch.acceptsInput, !suspended else { return }
        let area = Pill.clickArea(
            model.stage.pill, panel: contentFrame, drawn: model.drawn, canReply: model.replyTo != nil)
        let mouse = NSEvent.mouseLocation
        let over = area?.contains(mouse) == true || overTypingStep(mouse)
        if panel.ignoresMouseEvents == over { panel.ignoresMouseEvents = !over }
        #if DEBUG
            if hoverOverride != nil { return }
        #endif
        setHovering(over)
    }
}
