import SwiftUI

/// Transient pixels only. A draft can never be saved or used as edit history.
@MainActor @Observable final class DrawingDraft {
    let turn: String
    let inline: Bool
    private(set) var started = ContinuousClock.now
    #if DEBUG
        func simulateWait(_ duration: Duration) { started = .now - duration }
    #endif
    // Multiple 3D candidates may be validating concurrently.
    var checks = 0
    private(set) var image: NSImage?
    init(turn: String, inline: Bool) {
        self.turn = turn
        self.inline = inline
    }
    func show(_ data: Data) {
        guard let frame = NSImage(data: data) else { return }
        image = frame
    }
}

struct DraftCard: View {
    let draft: DrawingDraft
    var reduced = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        Look.visualSurface
            .aspectRatio(2, contentMode: .fit)
            .overlay {
                if let image = draft.image {
                    Image(nsImage: image).resizable().scaledToFit().id(ObjectIdentifier(image))
                        .transition(.opacity)
                } else {
                    DrawingInk(draft: draft, reduced: reduced || reduceMotion)
                }
            }
            .overlay(alignment: .bottomLeading) {
                if draft.image != nil {
                    Text("Draft").font(.caption.weight(.medium)).foregroundStyle(.white)
                        .padding(.horizontal, Look.Space.x8).padding(.vertical, 4)
                        .background(.black.opacity(0.6), in: Capsule()).padding(Look.Space.x12)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: Look.Radius.lg, style: .continuous))
            .animation(reduced || reduceMotion ? nil : .easeInOut(duration: 0.28), value: draft.image)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(draft.image == nil ? "Preparing drawing" : "Drawing in progress")
    }
}
