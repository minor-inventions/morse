import MorseCore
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

/// Settings comes up centered on the main window when that's open. Morse places it itself,
/// so AppKit keeps no frame for it, only Morse its size.
@MainActor
enum SettingsWindow {
    static let id = "morse-settings"
    static let pageKey = "settingsPage"
    static let sizeKey = "settingsSize"
    nonisolated static let defaultSize = CGSize(width: 760, height: 560)

    /// Opens Settings on `page`, or where it was last left.
    static func open(with openWindow: OpenWindowAction, at page: SettingsView.Section? = nil) {
        if let page { AppDefaults.shared.set(page.rawValue, forKey: pageKey) }
        keepSize()
        WindowFront.open(id: id, with: openWindow, centeredOver: MainWindow.id)
    }

    static var window: NSWindow? { WindowFront.window(id) }

    /// Where SwiftUI puts a new Settings window, which it does itself as it first shows one
    /// (the first open after launch; after that the closed window is kept and `WindowFront`
    /// places it): centered on the main window when that's open, else where macOS puts
    /// windows. Either way at the size Settings was last left at.
    /// SwiftUI's placement closure isn't marked main-actor, but it runs as SwiftUI makes the
    /// window, on the main thread.
    nonisolated static func placement() -> WindowPlacement {
        let (topLeft, size) = MainActor.assumeIsolated { () -> (CGPoint?, CGSize) in
            let size = savedSize
            guard let main = MainWindow.window, let primary = NSScreen.screens.first else { return (nil, size) }
            let origin = WindowCentering.origin(
                for: size, over: main.frame, screens: NSScreen.screens.map(\.visibleFrame))
            // SwiftUI measures from the top-left of the main display, y down, as its
            // `DisplayProxy` frames do; AppKit from the bottom-left, y up.
            return (CGPoint(x: origin.x, y: primary.frame.maxY - origin.y - size.height), size)
        }
        return WindowPlacement(topLeft, size: size)
    }

    private static var savedSize: CGSize {
        let size = AppDefaults.shared.string(forKey: sizeKey).map(NSSizeFromString) ?? autosavedSize
        return size.width > 0 && size.height > 0 ? size : defaultSize
    }

    /// The size AppKit kept while it saved Settings' frame ("x y width height …"), so
    /// nobody's Settings shrinks back once when that stopped.
    private static var autosavedSize: CGSize {
        let parts =
            UserDefaults.standard.string(forKey: "NSWindow Frame MorseSettingsPages")?
            .split(separator: " ").compactMap { Double($0) } ?? []
        return parts.count >= 4 ? CGSize(width: parts[2], height: parts[3]) : .zero
    }

    private static var keepingSize = false

    /// Saves Settings' size each time the user finishes resizing it, for the next launch.
    private static func keepSize() {
        guard !keepingSize else { return }
        keepingSize = true
        NotificationCenter.default.addObserver(
            forName: NSWindow.didEndLiveResizeNotification, object: nil, queue: .main
        ) { note in
            guard let window = note.object as? NSWindow else { return }
            MainActor.assumeIsolated {
                guard window.identifier?.rawValue.hasPrefix(id) == true else { return }
                AppDefaults.shared.set(NSStringFromSize(window.frame.size), forKey: sizeKey)
            }
        }
    }
}

@MainActor
private enum WindowFront {
    /// With `centeredOver`, a window that wasn't open yet comes up centered on that window
    /// (on its screen, kept fully on it) when that one is open. One already open is only
    /// brought forward.
    static func open(id: String, with openWindow: OpenWindowAction, centeredOver anchorID: String? = nil) {
        // Minimized counts as open: it comes back where it was.
        let wasOpen = window(id, includingHidden: true).map { $0.isVisible || $0.isMiniaturized } ?? false
        NSApplication.shared.activate()
        openWindow(id: id)
        // SwiftUI has made the window (or kept the closed one) by now, but orders it on screen
        // only on a later turn of the run loop. Placed here, it shows up in place: moved after
        // it's on screen, it would be seen where it was last, then jump.
        if !wasOpen, let anchorID, let anchor = window(anchorID), let opened = window(id, includingHidden: true) {
            opened.setFrameOrigin(
                WindowCentering.origin(
                    for: opened.frame.size, over: anchor.frame, screens: NSScreen.screens.map(\.visibleFrame)))
        }
        Task {
            try? await Task.sleep(for: .milliseconds(100))
            guard let window = window(id) else { return }
            window.makeKeyAndOrderFront(nil)
            window.orderFrontRegardless()
            NSApplication.shared.activate()
        }
    }

    /// SwiftUI names a scene's window after its id, with a suffix.
    static func window(_ id: String, includingHidden: Bool = false) -> NSWindow? {
        NSApp.windows.first {
            (includingHidden || $0.isVisible) && $0.identifier?.rawValue.hasPrefix(id) == true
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
            if window.titlebarSeparatorStyle != .none { window.titlebarSeparatorStyle = .none }

            // Snapshots use the same windows, but their test sizes must not replace the saved frame.
            guard let frameName, !AppDefaults.snapshotting, window.frameAutosaveName != frameName else { return }
            window.setFrameAutosaveName(frameName)
        }
    }
}
