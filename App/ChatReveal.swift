import SwiftUI

/// Only the glass and the reveal move. The scroll view and field get their final
/// size immediately, including when a question restores the composer mid-turn.
struct ChatReveal: ViewModifier {
    let open: Bool
    let hasComposer: Bool
    let reduced: Bool
    let animation: Animation
    @State private var progress: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .modifier(ChatExpansion(open: open, hasComposer: hasComposer, reduced: reduced, progress: progress))
            .onChange(of: open, initial: true) {
                // Animate after layout so the field never travels in from a corner of the pill.
                withAnimation(animation) { progress = open ? 1 : 0 }
            }
    }
}

private struct ChatExpansion: ViewModifier, Animatable {
    let open: Bool
    let hasComposer: Bool
    let reduced: Bool
    nonisolated var progress: CGFloat
    @State private var lastHeight: CGFloat = Look.Voice.resting.height

    nonisolated var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    private var amount: CGFloat { min(1, max(0, progress)) }

    func body(content: Content) -> some View {
        let expansion = reduced ? 1 : amount
        let ink = reduced ? amount : max(0, (amount - 0.70) / 0.30)
        content
            .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { height in
                if open { lastHeight = height }
            }
            .geometryGroup()
            .opacity(open ? ink : 1 - amount)
            .scaleEffect(open ? max(0.70, expansion) : 1, anchor: .bottom)
            .background(alignment: .bottom) {
                if amount > 0 {
                    GeometryReader { proxy in
                        let height = open ? proxy.size.height : lastHeight
                        let size = glassSize(height: height, amount: expansion)
                        ChatCardGlass(hasComposer: hasComposer || !open)
                            .frame(width: size.width, height: size.height)
                            .opacity(reduced || !open ? amount : min(1, amount * 5))
                            .position(x: proxy.size.width / 2, y: proxy.size.height - size.height / 2)
                    }
                }
            }
    }

    /// Let the sides lead the top edge. Reversals retrace the same curve.
    private func glassSize(height: CGFloat, amount: CGFloat) -> CGSize {
        let start = Look.Voice.resting
        let width = amount * (2 - amount)
        return CGSize(
            width: start.width + (ChatCardGlass.width - start.width) * width,
            height: start.height + (height - start.height) * amount)
    }
}
