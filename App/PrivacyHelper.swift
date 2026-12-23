import AppKit
import MorseContext
import MorseCore
import MorseShell
import Observation
import SwiftUI

/// The small panel docked beside System Settings while Morse asks for a permission: Morse's
/// icon to drag into the list, one line, and ✕. It follows the window, hides while another
/// app is in front, and goes by itself the moment the permission is on, or when Settings
/// quits. Never key, so it never takes a click away from Settings.
@MainActor
final class PrivacyHelper {
    @Observable final class Model {
        var page = PrivacyPage.accessibility
        var line = ""
        enum Step { case drag, listed, stale }
        var step = Step.drag
        var listed: Bool { step != .drag }
        var stale: Bool { step == .stale }
        var recovery = false
        var session = 0
        var reopen: (@MainActor () -> Void)?
        var app: String { AppIdentity.current.name }
        var instruction: String {
            if stale { return "Access hasn’t appeared yet" }
            if listed { return "Turn on the switch next to \(app)" }
            return line
        }
        /// Counts each time the panel fades in, so the row nudges once per showing.
        var shown = 0
        @ObservationIgnored var close: () -> Void = {}
    }

    private var entry = PrivacyEntry()
    private let model = Model()
    private let log = Log.make("app")
    private var panel: NSPanel?
    private var watching: Task<Void, Never>?

    /// Shows the panel for `page` until `granted` says yes (then `then`), Settings goes, or ✕.
    func show(
        _ page: PrivacyPage, line: String? = nil, reopen: (@MainActor () -> Void)? = nil,
        recovery: Bool = false, granted: @escaping @MainActor () -> Bool,
        then: (@MainActor () -> Void)? = nil
    ) {
        model.session += 1
        model.page = page
        model.step = .drag
        model.recovery = recovery
        model.reopen = reopen
        if page.takesDrag && (reopen != nil || recovery) {
            model.line = "Drag \(model.app) into the list above"
        } else {
            model.line = line ?? entry.instructions(for: page, app: AppIdentity.current.name)
        }
        model.close = { [weak self] in self?.close() }
        let panel = panel ?? makePanel()
        self.panel = panel
        reset(panel)
        watching?.cancel()
        watching = Task { [weak self] in
            var watch = PrivacyWatch()
            while !Task.isCancelled, let self {
                if granted() {
                    entry.granted(page)
                    close()
                    then?()
                    return
                }
                let settings = SettingsWindow.current()
                switch watch.update(
                    visible: settings != nil,
                    running: !NSRunningApplication.runningApplications(withBundleIdentifier: SettingsWindow.bundleID)
                        .isEmpty
                ) {
                case .stop: return close()
                case .hide: panel.orderOut(nil)
                case .show:
                    guard let settings else { return }
                    // Just above Settings' window, not above every app: another app's window
                    // over Settings covers the panel too.
                    place(panel, beside: settings.bounds)
                    panel.order(.above, relativeTo: settings.number)
                    appear(panel)
                }
                try? await Task.sleep(for: .milliseconds(150))
            }
        }
    }

    func close() {
        watching?.cancel()
        watching = nil
        guard let panel, panel.isVisible else { return }
        let session = model.session
        fade(panel, to: 0) { [weak self] in
            if self?.model.session == session { panel.orderOut(nil) }
        }
    }

    /// Hidden until it first finds Settings, then faded in once.
    private func reset(_ panel: NSPanel) {
        panel.orderOut(nil)
        panel.alphaValue = 0
    }

    #if DEBUG
        /// `MORSE_SNAPSHOT_PRIVACY`: after the app opened a page for real, where the panel went
        /// beside System Settings, then each line it can say, light and dark.
        func snapshot(into folder: URL, save: (NSWindow, URL) -> Void) async {
            try? await Task.sleep(for: .seconds(4))
            guard let panel else { return log.error("privacy: no panel") }
            let settings = SettingsWindow.current().map { NSStringFromRect($0.bounds) } ?? "none"
            log.notice(
                "privacy: panel \(NSStringFromRect(panel.frame), privacy: .public) visible \(panel.isVisible) beside settings \(settings, privacy: .public)"
            )
            save(panel, folder.appendingPathComponent("privacy-docked.png"))
            let lines: [(String, PrivacyPage, Bool)] = [
                ("accessibility", .accessibility, false), ("stale", .accessibility, true),
                ("screen-recording", .screenRecording, false), ("microphone", .microphone, false),
            ]
            for (name, contrast, dark) in Look.snapshotLooks {
                Look.snapshotLook(contrast: contrast, dark: dark)
                for (kind, page, retry) in lines {
                    show(page, line: page.line(retry: retry)) { false }
                    try? await Task.sleep(for: .milliseconds(600))
                    save(panel, folder.appendingPathComponent("privacy-\(kind)\(name).png"))
                }
            }
            Look.snapshotLook(contrast: false, dark: nil)
            close()
            Log.make("snapshots").notice("snapshots done")
        }
    #endif

    private func place(_ panel: NSPanel, beside settings: CGRect) {
        let screen =
            NSScreen.screens.first {
                $0.frame.intersects(settings) && $0.frame.contains(CGPoint(x: settings.midX, y: settings.midY))
            }
            ?? NSScreen.main
        guard let visible = screen?.visibleFrame else { return }
        let size = panel.contentView?.fittingSize ?? panel.frame.size
        let frame = SettingsWindow.helperFrame(panel: size, beside: settings, screen: visible)
        if panel.frame != frame { panel.setFrame(frame, display: true) }
    }

    private func appear(_ panel: NSPanel) {
        guard panel.alphaValue == 0 else { return }
        model.shown += 1
        fade(panel, to: 1) {}
    }

    /// A short fade, in and out; none with Reduce Motion.
    private func fade(_ panel: NSPanel, to alpha: CGFloat, then done: @escaping @MainActor () -> Void) {
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            panel.alphaValue = alpha
            return done()
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = alpha > 0 ? 0.18 : 0.14
            context.timingFunction = CAMediaTimingFunction(name: alpha > 0 ? .easeOut : .easeIn)
            panel.animator().alphaValue = alpha
        } completionHandler: {
            MainActor.assumeIsolated { done() }
        }
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(
            contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.level = .normal
        panel.becomesKeyOnlyIfNeeded = true
        panel.hidesOnDeactivate = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.collectionBehavior = [.fullScreenAuxiliary, .moveToActiveSpace]
        panel.isMovableByWindowBackground = false
        let host = NSHostingView(rootView: PrivacyHelperView(model: model))
        host.sizingOptions = [.intrinsicContentSize]
        panel.contentView = host
        panel.setContentSize(host.fittingSize)
        return panel
    }
}

/// What the panel draws: the line, pointing up at the list, with ✕; under it Morse as a row
/// like the list's own, to pick up and drop there. The microphone's list takes no drop, so
/// it gets the line alone.
struct PrivacyHelperView: View {
    let model: PrivacyHelper.Model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// How far the row lifts toward the list when the panel appears.
    @State private var lift: CGFloat = 0

    /// The list's own icon size.
    private static let iconSize: CGFloat = 22
    private static let width: CGFloat = 400
    private static let nudge: CGFloat = 6

    var body: some View {
        VStack(alignment: .leading, spacing: Look.Space.x8) {
            HStack(alignment: .firstTextBaseline, spacing: Look.Space.x8) {
                if model.page.takesDrag && !model.listed {
                    Image(systemName: "arrow.up")
                        .font(Look.pageTitle)
                        .foregroundStyle(Look.setupLink)
                        .accessibilityHidden(true)
                }
                Text(model.instruction)
                    .font(Look.bodyMedium)
                    .foregroundStyle(Look.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button(action: model.close) {
                    Image(systemName: "xmark")
                        .font(Look.label)
                        .foregroundStyle(Look.quiet)
                        .frame(width: Look.hitTarget, height: Look.hitTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close")
            }
            if model.page.takesDrag {
                if model.listed {
                    guidance
                } else {
                    row
                    Button("Already listed?") { model.step = .listed }
                        .buttonStyle(.plain).foregroundStyle(Look.setupLink)
                }
            }
        }
        .padding(Look.Space.x12)
        .frame(width: Self.width)
        .fixedSize(horizontal: false, vertical: true)
        .background(Look.paper, in: RoundedRectangle(cornerRadius: Look.Radius.lg, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Look.Radius.lg, style: .continuous).strokeBorder(Look.rule))
        .onChange(of: model.shown) { nudge() }
    }

    private var guidance: some View {
        VStack(alignment: .leading, spacing: 8) {
            if model.stale {
                if model.recovery {
                    Text("If the switch is on, remove \(model.app) with −, then add it again.")
                }
                if let reopen = model.reopen {
                    Text(
                        model.recovery
                            ? "After turning it on again, reopen \(model.app) to check access."
                            : "If the switch is on, reopen \(model.app) to check again. Setup will continue here.")
                    Button("Reopen \(model.app)", action: reopen).buttonStyle(SetupAction())
                } else if !model.recovery {
                    Text(model.page.line(retry: true, app: model.app))
                }
            } else {
                Text(
                    model.page.reopens
                        ? "Choose Quit & Reopen if asked." : "Confirm with Touch ID or your password if asked.")
            }
            HStack {
                Button("Show app again") {
                    model.step = .drag
                }
                Spacer()
                if !model.stale { Button("Already on?") { model.step = .stale } }
            }.buttonStyle(.plain).foregroundStyle(Look.setupLink)
        }.font(Look.body).foregroundStyle(Look.windowHint).fixedSize(horizontal: false, vertical: true)
    }

    /// Morse as the list shows an app: its icon and name, in a row with a light border.
    private var row: some View {
        let session = model.session
        return HStack(spacing: Look.Space.x8) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: Bundle.main.bundlePath))
                .resizable()
                .frame(width: Self.iconSize, height: Self.iconSize)
            Text(AppIdentity.current.name).font(Look.body).foregroundStyle(Look.ink)
            Spacer(minLength: 0)
            Image(systemName: "line.3.horizontal")
                .font(Look.label)
                .foregroundStyle(Look.quiet)
        }
        .padding(.horizontal, Look.Row.inset)
        .frame(height: Look.Row.compact + Look.Space.x8)
        .background(Look.paper2, in: RoundedRectangle(cornerRadius: Look.Radius.sm, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Look.Radius.sm, style: .continuous).strokeBorder(Look.rule))
        .contentShape(Rectangle())
        .offset(y: lift)
        .pointerStyle(.grabIdle)
        .overlay {
            PrivacyDragSource {
                if model.session == session { model.step = .listed }
            }
        }
        .help("Drag into the list in System Settings")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(model.app). Drag into the list in System Settings.")
    }

    /// Once per showing, after the fade: the row lifts toward the list and settles, saying it
    /// moves and which way. Nothing with Reduce Motion.
    private func nudge() {
        guard model.page.takesDrag, !reduceMotion else { return }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(250))
            withAnimation(.easeOut(duration: 0.16)) { lift = -Self.nudge }
            try? await Task.sleep(for: .milliseconds(160))
            withAnimation(.spring(duration: 0.4, bounce: 0.35)) { lift = 0 }
        }
    }
}

#if DEBUG
    extension AppModel {
        /// `MORSE_SNAPSHOT_PRIVACY=1`: open Screen Recording for real and shoot only the
        /// panel beside System Settings. False, doing nothing, when it isn't set.
        func snapshotPrivacy(into folder: URL, save: (NSWindow, URL) -> Void) async -> Bool {
            guard ProcessInfo.processInfo.environment["MORSE_SNAPSHOT_PRIVACY"] != nil else { return false }
            openScreenRecording()
            await privacyHelper.snapshot(into: folder, save: save)
            return true
        }
    }
#endif
