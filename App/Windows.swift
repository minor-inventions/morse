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
        #if DEBUG
            if AppDefaults.snapshotting && !WindowTrace.on {
                openWindow(id: id)
                return
            }
        #endif
        // Become a regular app before activation so macOS installs the SwiftUI menus.
        if NSApp.activationPolicy() != .regular { NSApp.setActivationPolicy(.regular) }
        NSApplication.shared.activate()
        openWindow(id: id)
        // As a menu bar app Morse can otherwise wind up behind the foreground app.
        Task {
            try? await Task.sleep(for: .milliseconds(100))
            guard let window else { return }
            window.makeKeyAndOrderFront(nil)
            window.orderFrontRegardless()
            // A background launch can leave the previous app active after activate().
            if !NSApp.isActive { NSApp.activate(ignoringOtherApps: true) }
        }
    }
}

/// A single-window scene needs a File command for SwiftUI to include File and its native Close item.
struct MorseCommands: Commands {
    @Environment(\.openWindow) private var openWindow
    let updates: Updates

    var body: some Commands {
        CommandGroup(after: .appInfo) {
            if updates.isAvailable {
                Button("Check for Updates…") { updates.checkNow() }
            }
        }
        CommandGroup(replacing: .newItem) {
            Button("Open Morse") { MainWindow.open(with: openWindow, at: .home) }
        }
        CommandGroup(replacing: .appSettings) {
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
