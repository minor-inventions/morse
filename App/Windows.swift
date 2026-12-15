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
        WindowFront.open(id: id, with: openWindow, centeredOver: MainWindow.id)
    }

    static var window: NSWindow? { WindowFront.window(id) }
}

@MainActor
private enum WindowFront {
    /// With `centeredOver`, a window that wasn't open yet comes up centered on that window
    /// (on its screen, kept fully on it) when that one is open. One already open is only
    /// brought forward.
    static func open(id: String, with openWindow: OpenWindowAction, centeredOver anchorID: String? = nil) {
        let wasOpen = window(id) != nil
        NSApplication.shared.activate()
        openWindow(id: id)
        Task {
            try? await Task.sleep(for: .milliseconds(100))
            guard let window = window(id) else { return }
            if !wasOpen, let anchorID, let anchor = Self.window(anchorID) {
                window.setFrame(centered(window.frame, over: anchor), display: true)
            }
            window.makeKeyAndOrderFront(nil)
            window.orderFrontRegardless()
            NSApplication.shared.activate()
        }
    }

    /// `frame` moved to the middle of `anchor`, then pulled back inside the screen `anchor` is on.
    static func centered(_ frame: NSRect, over anchor: NSWindow) -> NSRect {
        var result = frame
        result.origin.x = anchor.frame.midX - frame.width / 2
        result.origin.y = anchor.frame.midY - frame.height / 2
        guard let area = (anchor.screen ?? NSScreen.main)?.visibleFrame else { return result }
        result.origin.x = max(area.minX, min(result.origin.x, area.maxX - result.width))
        result.origin.y = max(area.minY, min(result.origin.y, area.maxY - result.height))
        return result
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
