import AppKit
import SwiftUI

/// The pill's window, at either end of the screen: clear and floating over every app.
final class PlaceWindow: NSPanel {
    /// Only an explicitly opened Quick Note may borrow the keyboard.
    weak var noteField: NSTextView?
    override var canBecomeKey: Bool { noteField != nil }
    override var canBecomeMain: Bool { false }

    init(size: CGSize) {
        super.init(
            contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        hidesOnDeactivate = false
        allowsToolTipsWhenApplicationIsInactive = true
        isReleasedWhenClosed = false
        animationBehavior = .none
        // Clicks go to whatever is under the window, except while the pointer is over the pill.
        ignoresMouseEvents = true
    }

    // AppKit would push a window at the top of the screen below the menu bar.
    override func constrainFrameRect(_ rect: NSRect, to screen: NSScreen?) -> NSRect { rect }
}

/// Hosts the pill. Takes the first click, so the pill works without Morse being
/// the active app (and without becoming it), and reports pointer exits from the
/// panel even while another app is active.
final class PillHost<Content: View>: NSHostingView<Content> {
    var onPointer: () -> Void = {}
    private var pointerArea: NSTrackingArea?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        guard AppDefaults.launch.acceptsInput else { return }
        // Only ours: SwiftUI keeps its own tracking areas on this view.
        if let pointerArea { removeTrackingArea(pointerArea) }
        // Keep moves arriving while inactive. The local event monitor handles them once.
        // Track exits separately so crossing windows can still collapse the pill immediately.
        let area = NSTrackingArea(
            rect: .zero, options: [.activeAlways, .inVisibleRect, .mouseMoved, .mouseEnteredAndExited], owner: self)
        addTrackingArea(area)
        pointerArea = area
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        onPointer()
    }
}
