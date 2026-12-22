import AppKit
import SwiftUI

/// Keeps the menu bar popover's window the size of what it shows, top edge against the
/// menu bar. SwiftUI grows the window when the content does but never shrinks it back:
/// open the popover, dictate, and the status line that came and went left an empty panel
/// behind the menu.
struct MenuBarFit: ViewModifier {
    @State private var host = Host()

    func body(content: Content) -> some View {
        content
            .background(Finder(host: host))
            .onGeometryChange(for: CGFloat.self, of: \.size.height) { host.fit(height: $0) }
            // Changes while it was closed: fit again once the window is back on screen.
            .onAppear { DispatchQueue.main.async { host.refit() } }
    }

    @MainActor final class Host {
        weak var window: NSWindow? { didSet { refit() } }
        private var height: CGFloat?

        func refit() { if let height { fit(height: height) } }

        func fit(height: CGFloat) {
            self.height = height
            guard let window, window.isVisible else { return }
            let content = window.contentRect(forFrameRect: window.frame)
            guard abs(content.height - height) >= 1 else { return }
            // Keep the top where it is: AppKit keeps the bottom unless told otherwise.
            let fitted = NSRect(x: content.minX, y: content.maxY - height, width: content.width, height: height)
            window.setFrame(window.frameRect(forContentRect: fitted), display: true)
        }
    }

    private struct Finder: NSViewRepresentable {
        let host: Host

        func makeNSView(context: Context) -> NSView { NSView() }

        func updateNSView(_ view: NSView, context: Context) {
            DispatchQueue.main.async {
                if host.window !== view.window { host.window = view.window }
            }
        }
    }
}

@MainActor enum StatusMenu {
    // Let MenuBarExtra toggle its own presentation state. Hiding the panel
    // directly leaves the next status item click trying to dismiss it again.
    static func dismiss() {
        Self.statusButton?.performClick(nil)
    }

    static var statusButton: NSStatusBarButton? {
        func find(_ view: NSView?) -> NSStatusBarButton? {
            guard let view else { return nil }
            if let button = view as? NSStatusBarButton { return button }
            return view.subviews.lazy.compactMap(find).first
        }
        return NSApp.windows.lazy.compactMap { find($0.contentView) }.first
    }
}
