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
    /// What the view draws. Changed only through `show` and `level`.
    @Observable final class Model {
        var pill = Pill.idle
        /// Recent voice levels, 0...1, oldest first: seven bars.
        var levels = [Double](repeating: 0, count: 7)
    }

    /// Room around the pill for its shadow. The window is this much bigger than
    /// the largest pill, and the pill sits at its bottom center.
    private static let size = CGSize(width: 240, height: 56)
    private static let shadowRoom: CGFloat = 8

    private let model = Model()
    private let panel: NSPanel
    private var observers: [NSObjectProtocol] = []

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
        // Nothing in the pill is clickable yet: clicks go to whatever is under it.
        panel.ignoresMouseEvents = true
        panel.contentView = NSHostingView(rootView: PillView(model: model))
        place()
        panel.orderFrontRegardless()

        // Follow the screen you're working on, and the Dock as it moves or hides.
        let center = NotificationCenter.default
        let workspace = NSWorkspace.shared.notificationCenter
        // Delivered on the main queue, so the panel moves before the next frame.
        // The panel lives as long as the app, so the observers are never removed.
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
    }

    func show(_ pill: Pill) {
        guard pill != model.pill else { return }
        if pill == .listening || pill == .handsFree {
            model.levels = model.levels.map { _ in 0 }
        }
        model.pill = pill
        place()
    }

    #if DEBUG
        /// For `MORSE_SNAPSHOTS`: the panel, to capture it.
        var window: NSPanel { panel }
    #endif

    /// The latest voice level, 0...1. The bars scroll left as levels come in.
    func level(_ level: Double) {
        model.levels = Array(model.levels.dropFirst()) + [level]
    }

    /// Bottom center of the screen with keyboard focus, above the Dock.
    private func place() {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        var frame = Pill.frame(size: Self.size, screen: screen.frame, visible: screen.visibleFrame)
        frame.origin.y -= Self.shadowRoom
        if panel.frame != frame { panel.setFrame(frame, display: true) }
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
                .padding(.bottom, 8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // Size changes are quick and quiet; they happen on every dictation.
        .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: model.pill)
    }

    @ViewBuilder private var pill: some View {
        switch model.pill {
        case .idle:
            Capsule()
                .fill(.black.opacity(0.28))
                .overlay(Capsule().strokeBorder(.white.opacity(0.35), lineWidth: 0.5))
                .frame(width: 40, height: 8)
                .accessibilityLabel("Morse")
        case .listening, .handsFree:
            LevelBars(levels: model.levels)
                .padding(.horizontal, 12)
                .frame(height: 30)
                .background(HUD())
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Morse is listening")
        case .working:
            HStack(spacing: 4) {
                ForEach([1.0, 0.6, 0.3], id: \.self) { opacity in
                    Circle().fill(.white.opacity(opacity)).frame(width: 5, height: 5)
                }
            }
            .padding(.horizontal, 14)
            .frame(height: 30)
            .background(HUD())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Morse is working")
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

/// The live voice level: one bar per recent reading, newest on the right.
private struct LevelBars: View {
    let levels: [Double]

    var body: some View {
        HStack(spacing: 2) {
            ForEach(levels.indices, id: \.self) { index in
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(.white)
                    .frame(width: 3, height: 3 + 13 * levels[index])
            }
        }
        .frame(height: 16)
    }
}
