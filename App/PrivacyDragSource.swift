import MorseShell
import SwiftUI

/// SwiftUI's onDrag fires at lift, even if the user cancels. Wait for the destination
/// to accept the file URL before retiring the row. This never proves a permission.
struct PrivacyDragSource: NSViewRepresentable {
    let accepted: () -> Void

    func makeNSView(context: Context) -> Source { Source() }
    func updateNSView(_ view: Source, context: Context) { view.accepted = accepted }

    final class Source: NSView, NSDraggingSource {
        var accepted: () -> Void = {}
        private var completion: (() -> Void)?
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) {}
        override func mouseDragged(with event: NSEvent) {
            guard completion == nil else { return }
            completion = accepted
            let item = NSDraggingItem(pasteboardWriter: PrivacyDrag.application)
            let point = convert(event.locationInWindow, from: nil)
            let icon = NSWorkspace.shared.icon(forFile: Bundle.main.bundlePath)
            item.setDraggingFrame(NSRect(x: point.x - 16, y: point.y - 16, width: 32, height: 32), contents: icon)
            beginDraggingSession(with: [item], event: event, source: self)
        }
        func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext)
            -> NSDragOperation
        {
            PrivacyDrag.operations
        }
        func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
            if PrivacyDrag.accepted(operation) { completion?() }
            completion = nil
        }
    }
}
