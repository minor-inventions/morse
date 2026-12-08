import AppKit
import MorseCore
import Observation
import SwiftUI

/// The pill at the bottom center of the screen you're working on. A borderless
/// panel that floats over every app, full-screen ones too, and never becomes key,
/// so the paste still lands in the app you were in. `Pill` decides what it shows
/// and where; this only draws it.
@MainActor
final class PillPanel {
    /// What the view draws. Changed only through this class.
    @Observable final class Model {
        var pill = Pill.idle
        /// Recent voice levels, 0...1, oldest first: seven bars.
        var levels = [Double](repeating: 0, count: 7)
        /// The pointer is over the idle line.
        var hovering = false
        /// The key to name when hovering, like ⌥Space.
        var key = ""
        /// When listening started, for the hands-free clock.
        var since = Date.now
        /// The pill's size as drawn, so only it takes clicks.
        @ObservationIgnored var drawn = CGSize.zero {
            // A new size after a state change: re-check whether the pointer is over it.
            didSet { drawnChanged() }
        }
        @ObservationIgnored var drawnChanged: () -> Void = {}
        @ObservationIgnored var click: () -> Void = {}
        @ObservationIgnored var fix: () -> Void = {}
        @ObservationIgnored var dismiss: () -> Void = {}
    }

    /// Room around the pill for its shadow. The window is this much bigger than
    /// the largest pill, and the pill sits at its bottom center.
    /// Tall enough for a problem that takes two lines.
    private static let size = CGSize(width: 520, height: 72)

    private let model = Model()
    private let panel: NSPanel
    private var observers: [NSObjectProtocol] = []
    private var mouse: [Any] = []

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
        panel = NSPanel(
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
        guard pill != model.pill else { return }
        let wasListening = model.pill == .listening || model.pill == .handsFree
        if pill == .listening || pill == .handsFree, !wasListening {
            model.levels = model.levels.map { _ in 0 }
            model.since = .now
        }
        model.pill = pill
        place()
        pointerMoved()
    }

    #if DEBUG
        /// For `MORSE_SNAPSHOTS`: the panel, to capture it.
        var window: NSPanel { panel }
        /// For `MORSE_SNAPSHOTS`: draw the hover state, whatever the pointer does.
        func hover(_ on: Bool) {
            hoverOverride = on ? true : nil
            model.hovering = on
        }
        private var hoverOverride: Bool?
    #endif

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
    /// talking) and hands-free (to finish). Everywhere else, clicks pass through.
    private func pointerMoved() {
        let area = Pill.clickArea(model.pill, panel: panel.frame, drawn: model.drawn)
        let over = area?.contains(NSEvent.mouseLocation) ?? false
        if panel.ignoresMouseEvents == over { panel.ignoresMouseEvents = !over }
        let hovering: Bool
        switch model.pill {
        case .idle, .locked: hovering = over
        default: hovering = false
        }
        #if DEBUG
            if let hoverOverride {
                model.hovering = hoverOverride
                return
            }
        #endif
        if model.hovering != hovering { model.hovering = hovering }
    }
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

/// Draws one `Pill` state, bottom-centered in the panel.
struct PillView: View {
    let model: PillPanel.Model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack {
            Spacer(minLength: 0)
            pill
                .onGeometryChange(for: CGSize.self, of: \.size) { model.drawn = $0 }
                .padding(.bottom, Pill.shadowRoom)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // Size changes are quick and quiet; they happen on every dictation.
        .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: shape)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: model.hovering)
    }

    /// What changes the pill's shape. Download progress ticks many times a second,
    /// so it doesn't animate.
    private var shape: Pill {
        if case .download(.downloading) = model.pill { return .download(.downloading(0)) }
        return model.pill
    }

    @ViewBuilder private var pill: some View {
        switch model.pill {
        case .idle where model.hovering:
            Button(action: model.click) {
                Text(model.key)
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.8))
                    .padding(.horizontal, 14)
                    .frame(height: 30)
                    .background(HUD())
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Talk to Morse")
        case .locked(let app) where model.hovering:
            Button(action: model.click) {
                HStack(spacing: 8) {
                    Image(systemName: "lock.fill").font(.system(size: 10))
                    Text(Pill.lockMessage(app: app, key: model.key)).font(.system(size: 12)).lineLimit(1)
                }
                .foregroundStyle(.white.opacity(0.85))
                .padding(.horizontal, 12)
                .frame(height: 30)
                .background(HUD())
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .frame(maxWidth: 500)
            .accessibilityLabel(Pill.lockMessage(app: app, key: model.key))
            .accessibilityHint("Click to talk to Morse")
        case .locked:
            Image(systemName: "lock.fill")
                .font(.system(size: 9))
                .foregroundStyle(.black.opacity(0.7))
                .frame(width: 30, height: 20)
                .background(
                    Capsule().fill(.white.opacity(0.35))
                        .overlay(Capsule().strokeBorder(.black.opacity(0.15), lineWidth: 0.5))
                )
                .accessibilityLabel("Morse can't hear its key in this app")
        case .idle:
            // The mark, faint (decision record 11).
            Mark.idle.view(height: 8)
                .foregroundStyle(.white.opacity(0.65))
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(
                    Capsule()
                        .fill(.black.opacity(0.28))
                        .overlay(Capsule().strokeBorder(.white.opacity(0.35), lineWidth: 0.5))
                )
                .accessibilityLabel("Morse")
        case .listening:
            LevelBars(levels: model.levels)
                .padding(.horizontal, 12)
                .frame(height: 30)
                .background(HUD())
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Morse is listening")
        case .handsFree:
            HStack(spacing: 8) {
                LevelBars(levels: model.levels)
                TimelineView(.periodic(from: model.since, by: 1)) { context in
                    Text(Pill.clock(context.date.timeIntervalSince(model.since)))
                        .font(.system(size: 12).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.8))
                }
                Button(action: model.click) {
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(.white)
                        .frame(width: 7, height: 7)
                        .frame(width: 20, height: 20)
                        .background(Circle().fill(.white.opacity(0.16)))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Finish")
            }
            .padding(.leading, 12)
            .padding(.trailing, 5)
            .frame(height: 30)
            .background(HUD())
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Morse is listening hands-free")
        case .problem(let problem):
            HStack(spacing: 8) {
                // The ! sits in the mark's full 22 pt box; trim the empty sides.
                Mark.problem.view(height: 12).foregroundStyle(.white)
                    .padding(.horizontal, -4)
                    .accessibilityHidden(true)
                // Two lines rather than cut off mid-sentence.
                Text(problem.message)
                    .font(.system(size: 12))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .truncationMode(.tail)
                    .fixedSize(horizontal: false, vertical: true)
                if let fix = problem.fix {
                    Button(action: model.fix) {
                        Text(fix.label)
                            .font(.system(size: 12))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10)
                            .frame(height: 22)
                            .background(Capsule().fill(Color.accentColor))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
                Button(action: model.dismiss) {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.6))
                        .frame(width: 20, height: 20)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Dismiss")
            }
            .padding(.leading, 12)
            .padding(.trailing, 6)
            .padding(.vertical, 6)
            .frame(minHeight: 34)
            .background(HUD())
            .frame(maxWidth: 500)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(problem.message)
        case .hint(let key):
            Button(action: model.click) {
                Text(Pill.hintMessage(key: key))
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.9))
                    .padding(.horizontal, 14)
                    .frame(height: 30)
                    .background(HUD())
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Pill.hintMessage(key: key))
            .accessibilityHint("Click to talk to Morse")
        case .download(let download):
            HStack(spacing: 8) {
                Text(download.message)
                    .font(.system(size: 12).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.85))
                if case .downloading(let fraction) = download {
                    Capsule()
                        .fill(.white.opacity(0.2))
                        .frame(width: 48, height: 3)
                        .overlay(alignment: .leading) {
                            Capsule().fill(.white).frame(width: 48 * min(1, max(0, fraction)), height: 3)
                        }
                }
            }
            .padding(.horizontal, 14)
            .frame(height: 30)
            .background(HUD())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(download.message)
        case .working:
            WorkingDots()
                .padding(.horizontal, 14)
                .frame(height: 30)
                .background(HUD())
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Morse is working")
        case .cleaning(let provider):
            HStack(spacing: 8) {
                WorkingDots()
                Text(Pill.cleaningMessage(provider: provider))
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.85))
                    .lineLimit(1)
            }
            .padding(.horizontal, 14)
            .frame(height: 30)
            .background(HUD())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Pill.cleaningMessage(provider: provider))
        }
    }
}

/// The mark at work: the dash broken into three dots, fading (decision record 11).
private struct WorkingDots: View {
    var body: some View {
        HStack(spacing: 4) {
            ForEach([1.0, 0.6, 0.3], id: \.self) { opacity in
                Circle().fill(.white.opacity(opacity)).frame(width: 5, height: 5)
            }
        }
    }
}

/// The dark capsule behind every active state.
private struct HUD: View {
    var body: some View {
        Capsule()
            .fill(Color(white: 0.12, opacity: 0.9))
            .overlay(Capsule().strokeBorder(.white.opacity(0.14), lineWidth: 0.5))
            .shadow(color: .black.opacity(0.25), radius: 6, y: 3)
    }
}

/// The live voice level: one bar per recent reading, newest on the right, after the
/// mark's dot. The dash has come alive, as in the menu bar (decision record 11).
private struct LevelBars: View {
    let levels: [Double]

    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(.white).frame(width: 5, height: 5)
            HStack(spacing: 2) {
                ForEach(levels.indices, id: \.self) { index in
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(.white)
                        .frame(width: 3, height: 3 + 13 * levels[index])
                }
            }
        }
        .frame(height: 16)
    }
}

/// Gives the app model a way to open Morse Settings, which only a view can do.
/// Put on the menu bar label, which exists for the app's whole life.
struct OpensSettings: ViewModifier {
    let model: AppModel
    @Environment(\.openWindow) private var openWindow

    func body(content: Content) -> some View {
        content.task {
            model.openSettings = { SettingsWindow.open(with: openWindow) }
            // The first launch ever: the window opens on the setup screen, once.
            if model.startSetupAtLaunch() { SettingsWindow.open(with: openWindow) }
        }
    }
}
