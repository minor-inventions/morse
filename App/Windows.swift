import SwiftUI

/// There is one window for Morse. The old scene ID and page key keep existing window state.
@MainActor
enum MainWindow {
    static let id = "settings"
    static let pageKey = "settingsSection"
    static let settings = SettingsNavigation()

    static var window: NSWindow? {
        NSApp.windows.first { $0.isVisible && $0.identifier?.rawValue.hasPrefix(id) == true }
    }

    static func openSettings(with openWindow: OpenWindowAction, at section: SettingsView.Section? = nil) {
        settings.show(section)
        open(with: openWindow, at: .settings)
    }

    static func open(with openWindow: OpenWindowAction, at page: MainView.Page? = nil) {
        if let page { AppDefaults.shared.set(page.rawValue, forKey: pageKey) }
        if AppDefaults.snapshotting {
            openWindow(id: id)
            return
        }
        NSApplication.shared.activate()
        openWindow(id: id)
        // As a menu bar app Morse can otherwise wind up behind the foreground app.
        Task {
            try? await Task.sleep(for: .milliseconds(100))
            guard let window else { return }
            window.makeKeyAndOrderFront(nil)
            window.orderFrontRegardless()
            NSApplication.shared.activate()
        }
    }
}

/// ⌘, from Morse's own menu, when one of its windows is in front.
struct SettingsCommand: Commands {
    var body: some Commands {
        CommandGroup(replacing: .appSettings) { SettingsMenuItem() }
    }

    private struct SettingsMenuItem: View {
        @Environment(\.openWindow) private var openWindow

        var body: some View {
            Button("Settings…") { MainWindow.openSettings(with: openWindow) }
                .keyboardShortcut(",")
        }
    }
}

/// Extend both columns underneath the native title bar. AppKit still owns its buttons and dragging.
struct WindowStyle: NSViewRepresentable {
    /// Where AppKit keeps the window's size and place between launches; nil for a window
    /// Morse places itself.
    var frameName: String? = nil

    func makeNSView(context: Context) -> NSView { NSView() }

    func updateNSView(_ view: NSView, context: Context) {
        DispatchQueue.main.async {
            guard let window = view.window else { return }
            if !window.styleMask.contains(.fullSizeContentView) {
                window.styleMask.insert(.fullSizeContentView)
            }
            if window.titleVisibility != .hidden { window.titleVisibility = .hidden }
            if !window.titlebarAppearsTransparent { window.titlebarAppearsTransparent = true }
            if window.isOpaque { window.isOpaque = false }
            if window.backgroundColor != .clear { window.backgroundColor = .clear }
            if window.titlebarSeparatorStyle != .none { window.titlebarSeparatorStyle = .none }

            // Snapshots use the same windows, but their test sizes must not replace the saved frame.
            guard let frameName, !AppDefaults.snapshotting, window.frameAutosaveName != frameName else { return }
            window.setFrameAutosaveName(frameName)
        }
    }
}
