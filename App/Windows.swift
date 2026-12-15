import SwiftUI

/// Morse's two windows: the main one (Home, Assistant, Dictionary, and setup on first
/// launch) and Settings. Morse has no Dock icon, so macOS leaves a newly opened window
/// behind the active app unless Morse activates and orders it front itself.
///
/// Both are plain `Window` scenes, not SwiftUI's `Settings` scene: that one makes a
/// fixed-size window, and Settings should be resizable and keep its size.
@MainActor
enum MainWindow {
    /// Kept from when this window also held Settings; nothing saved depends on it.
    static let id = "settings"
    /// The page it shows, saved under the name it had when Settings lived here too.
    static let pageKey = "settingsSection"

    /// Opens the window on `page`, or where it was last left.
    static func open(with openWindow: OpenWindowAction, at page: MainView.Page? = nil) {
        if let page { AppDefaults.shared.set(page.rawValue, forKey: pageKey) }
        WindowFront.open(id: id, with: openWindow)
    }

    static var window: NSWindow? { WindowFront.window(id) }
}

@MainActor
enum SettingsWindow {
    static let id = "morse-settings"
    static let pageKey = "settingsPage"

    /// Opens Settings on `page`, or where it was last left.
    static func open(with openWindow: OpenWindowAction, at page: SettingsView.Section? = nil) {
        if let page { AppDefaults.shared.set(page.rawValue, forKey: pageKey) }
        WindowFront.open(id: id, with: openWindow)
    }

    static var window: NSWindow? { WindowFront.window(id) }
}

@MainActor
private enum WindowFront {
    static func open(id: String, with openWindow: OpenWindowAction) {
        NSApplication.shared.activate()
        openWindow(id: id)
        Task {
            try? await Task.sleep(for: .milliseconds(100))
            guard let window = window(id) else { return }
            window.makeKeyAndOrderFront(nil)
            window.orderFrontRegardless()
            NSApplication.shared.activate()
        }
    }

    /// SwiftUI names a scene's window after its id, with a suffix.
    static func window(_ id: String) -> NSWindow? {
        NSApp.windows.first {
            $0.isVisible && $0.identifier?.rawValue.hasPrefix(id) == true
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
            Button("Settings…") { SettingsWindow.open(with: openWindow) }
                .keyboardShortcut(",")
        }
    }
}

/// Extend both columns underneath the native title bar. AppKit still owns its buttons and dragging.
struct WindowStyle: NSViewRepresentable {
    /// Where AppKit keeps the window's size and place between launches.
    let frameName: String

    func makeNSView(context: Context) -> NSView { NSView() }

    func updateNSView(_ view: NSView, context: Context) {
        DispatchQueue.main.async {
            guard let window = view.window else { return }
            if !window.styleMask.contains(.fullSizeContentView) {
                window.styleMask.insert(.fullSizeContentView)
            }
            if window.titleVisibility != .hidden { window.titleVisibility = .hidden }
            if !window.titlebarAppearsTransparent { window.titlebarAppearsTransparent = true }
            if window.titlebarSeparatorStyle != .none { window.titlebarSeparatorStyle = .none }

            // Snapshots use the same windows, but their test sizes must not replace the saved frame.
            guard !AppDefaults.snapshotting, window.frameAutosaveName != frameName else { return }
            window.setFrameAutosaveName(frameName)
        }
    }
}
