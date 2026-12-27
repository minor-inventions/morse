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

/// A panel that's never key, but while there's something to type in it.
class PillWindow: NSPanel {
    var takesKeys = false
    override var canBecomeKey: Bool { takesKeys }
}

/// The pill's window, at either end of the screen: clear and floating over every app.
final class PlaceWindow: PillWindow {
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
        isReleasedWhenClosed = false
        animationBehavior = .none
        // Clicks go to whatever is under the window, except while the pointer is over the pill.
        ignoresMouseEvents = true
    }

    // A multiline SwiftUI field still uses AppKit's field editor. Insert at the
    // selection so Shift-Return neither submits the draft nor replaces the whole text.
    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, event.keyCode == 36, event.modifierFlags.contains(.shift),
            let editor = firstResponder as? NSTextView, editor.isFieldEditor, !editor.hasMarkedText()
        {
            editor.insertText("\n", replacementRange: editor.selectedRange())
            return
        }
        super.sendEvent(event)
    }

    // AppKit would push a window at the top of the screen below the menu bar.
    override func constrainFrameRect(_ rect: NSRect, to screen: NSScreen?) -> NSRect { rect }

    /// The card takes the keyboard while it's open, without making Morse the active app;
    /// closed, the keyboard goes back to the app in front.
    func takeKeys(_ on: Bool) {
        guard on != takesKeys else { return }
        takesKeys = on
        if on {
            makeKey()
            focusField()
        } else {
            resignKey()
        }
    }

    /// The card's text field takes the keyboard. SwiftUI's focus doesn't reach a field in a
    /// panel that's key while another app stays active, so it's set here, once the card is
    /// in the panel: the next turn of the main loop, or a few later when the card changes windows.
    private func focusField() {
        Task {
            for _ in 0..<10 {
                await Task.yield()
                guard takesKeys else { return }
                if let field = contentView?.firstSubview(of: NSTextField.self) {
                    // Else macOS opens its AutoFill panel under the card.
                    field.isAutomaticTextCompletionEnabled = false
                    makeFirstResponder(field)
                    // A soft wash of the glass's own white, the same whether or not Morse is the active app,
                    // not the system's grey or accent block.
                    (field.currentEditor() as? NSTextView)?.selectedTextAttributes = [
                        .backgroundColor: NSColor(Look.capsuleInk).withAlphaComponent(0.24)
                    ]
                    return
                }
                try? await Task.sleep(for: .milliseconds(16))
            }
        }
    }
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
