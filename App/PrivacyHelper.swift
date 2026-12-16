import AppKit
import MorseContext
import MorseCore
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
        @ObservationIgnored var close: () -> Void = {}
    }

    private let model = Model()
    private let log = Log.make("app")
    private var panel: NSPanel?
    private var watching: Task<Void, Never>?

    /// Shows the panel for `page` until `granted` says yes, Settings goes, or ✕.
    func show(_ page: PrivacyPage, line: String, granted: @escaping @MainActor () -> Bool) {
        model.page = page
        model.line = line
        model.close = { [weak self] in self?.close() }
        let panel = panel ?? makePanel()
        self.panel = panel
        if !panel.isVisible { reset(panel) }
        watching?.cancel()
        watching = Task { [weak self] in
            var seen = false
            // Settings takes a moment to open; give up if it never does.
            let deadline = Date().addingTimeInterval(10)
            while !Task.isCancelled, let self {
                if granted() { return close() }
                let settings = SettingsWindow.current()
                let running = !NSRunningApplication.runningApplications(
                    withBundleIdentifier: SettingsWindow.bundleID
                ).isEmpty
                if settings != nil { seen = true }
                if (seen && !running) || (!seen && Date() > deadline) { return close() }
                if let settings {
                    // Just above Settings' window, not above every app: another app's window
                    // over Settings covers the panel too.
                    place(panel, beside: settings.bounds)
                    panel.order(.above, relativeTo: settings.number)
                    appear(panel)
                } else {
                    panel.orderOut(nil)
                }
                try? await Task.sleep(for: .milliseconds(150))
            }
        }
    }

    func close() {
        watching?.cancel()
        watching = nil
        guard let panel, panel.isVisible else { return }
        fade(panel, to: 0) { panel.orderOut(nil) }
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
                ("accessibility", .accessibility, true), ("stale", .accessibility, false),
                ("microphone", .microphone, true),
            ]
            for (name, contrast, dark) in Look.snapshotLooks {
                Look.snapshotLook(contrast: contrast, dark: dark)
                for (kind, page, forgot) in lines {
                    show(page, line: page.line(forgotOld: forgot)) { false }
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

/// What the panel draws: the icon, the line, ✕.
struct PrivacyHelperView: View {
    let model: PrivacyHelper.Model
    /// Morse's icon, as Finder shows it.
    private static let iconSize: CGFloat = 44
    private static let width: CGFloat = 300

    var body: some View {
        HStack(alignment: .center, spacing: Look.Space.x12) {
            icon
            Text(model.line)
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
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .padding(Look.Space.x12)
        .frame(width: Self.width)
        .fixedSize(horizontal: false, vertical: true)
        .background(Look.paper, in: RoundedRectangle(cornerRadius: Look.Radius.lg, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Look.Radius.lg, style: .continuous).strokeBorder(Look.rule))
    }

    @ViewBuilder private var icon: some View {
        let image = Image(nsImage: NSWorkspace.shared.icon(forFile: Bundle.main.bundlePath))
            .resizable()
            .frame(width: Self.iconSize, height: Self.iconSize)
        if model.page.takesDrag {
            image
                .onDrag { NSItemProvider(object: Bundle.main.bundleURL as NSURL) }
                .help("Drag into the list")
                .accessibilityLabel("Morse. Drag into the list in System Settings.")
        } else {
            image.accessibilityHidden(true)
        }
    }
}
