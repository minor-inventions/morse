import SwiftUI

/// Transient pixels only. A draft can never be saved or used as edit history.
@MainActor @Observable final class DrawingDraft {
    let turn: String
    let inline: Bool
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        Look.visualSurface
            .aspectRatio(2, contentMode: .fit)
            .overlay {
                if let image = draft.image {
                    Image(nsImage: image).resizable().scaledToFit().id(ObjectIdentifier(image))
                        .transition(.opacity)
                } else {
                    Canvas { context, size in
                        for x in stride(from: 0.0, to: size.width, by: 18) {
                            for y in stride(from: 0.0, to: size.height, by: 18) {
                                context.fill(
                                    Path(ellipseIn: CGRect(x: x, y: y, width: 1.5, height: 1.5)),
                                    with: .color(.white.opacity(0.18)))
                            }
                        }
                    }
                    HStack {
                        if !reduceMotion { ProgressView().controlSize(.small).tint(.white) }
                        Text("Drawing…").font(.callout).foregroundStyle(.white)
                    }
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
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.28), value: draft.image)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(draft.image == nil ? "Preparing drawing" : "Drawing in progress")
    }
}
