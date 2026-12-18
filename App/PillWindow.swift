import AppKit
import SwiftUI

extension NSView {
    /// The first view of `type` below this one, depth first.
    func firstSubview<T: NSView>(of type: T.Type) -> T? {
        for view in subviews {
            if let match = view as? T ?? view.firstSubview(of: type) { return match }
        }
        return nil
    }
}

/// The pill's window: never key, but while the card is open.
final class PillWindow: NSPanel {
    var takesKeys = false
    override var canBecomeKey: Bool { takesKeys }
}

/// Hosts the pill. Takes the first click, so the pill works without Morse being
/// the active app (and without becoming it), and reports pointer moves over the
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
        let area = NSTrackingArea(
            rect: .zero, options: [.activeAlways, .inVisibleRect, .mouseMoved, .mouseEnteredAndExited], owner: self)
        addTrackingArea(area)
        pointerArea = area
    }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        onPointer()
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        onPointer()
    }
}
