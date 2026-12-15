// This window deliberately exposes no Accessibility targets for the painted controls.
// A test owns the child and reads its receipts over a pipe. It cannot address another app.
import AppKit

final class PaintedBoard: NSView {
    private var tapped = false
    private var dragged = false
    private var tracking = false

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func isAccessibilityElement() -> Bool { false }

    override func draw(_ rect: NSRect) {
        NSColor.white.setFill()
        bounds.fill()
        for (i, title) in [tapped ? "Marked" : "Apricot", dragged ? "Moved" : "Basket"].enumerated() {
            let region = NSRect(x: 35 + i * 240, y: 54, width: 190, height: 94)
            NSColor(calibratedRed: 0.87, green: 0.94, blue: 0.99, alpha: 1).setFill()
            NSBezierPath(roundedRect: region, xRadius: 15, yRadius: 15).fill()
            let label = NSAttributedString(
                string: title,
                attributes: [.font: NSFont.systemFont(ofSize: 24, weight: .semibold), .foregroundColor: NSColor.black])
            label.draw(at: NSPoint(x: region.midX - label.size().width / 2, y: region.midY - label.size().height / 2))
        }
    }

    override func mouseDown(with event: NSEvent) {
        let location = convert(event.locationInWindow, from: nil)
        tracking = location.x < 236 && location.y > 42 && location.y < 166
        record("down \(event.clickCount) \(Int(location.x)) \(Int(location.y))")
    }

    override func mouseDragged(with event: NSEvent) {}
    override func mouseUp(with event: NSEvent) {
        let location = convert(event.locationInWindow, from: nil)
        if tracking, location.x > 260 {
            dragged = true
            record("moved")
        } else if tracking {
            tapped.toggle()
            record(tapped ? "marked" : "cleared")
        }
        tracking = false
        needsDisplay = true
    }
    override func rightMouseDown(with event: NSEvent) { record("context") }
    override func scrollWheel(with event: NSEvent) { record("scrolled") }
    private func record(_ event: String) { FileHandle.standardOutput.write(Data((event + "\n").utf8)) }
}

@main @MainActor struct CanvasFixture {
    static func main() {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.accessory)
        let panel = NSPanel(
            contentRect: NSRect(x: -30000, y: -30000, width: 500, height: 208),
            styleMask: [.titled, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.title = "Morse Synthetic Canvas"
        panel.hidesOnDeactivate = false
        panel.isExcludedFromWindowsMenu = true
        panel.isRestorable = false
        panel.animationBehavior = .none
        panel.isReleasedWhenClosed = false
        panel.contentView = PaintedBoard(frame: NSRect(x: 0, y: 0, width: 500, height: 208))
        panel.orderBack(nil)
        panel.displayIfNeeded()
        DispatchQueue.main.asyncAfter(deadline: .now() + 60) { exit(0) }
        FileHandle.standardOutput.write(Data("ready\n".utf8))
        withExtendedLifetime(panel) { NSApp.run() }
    }
}
