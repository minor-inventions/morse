import SwiftUI

@MainActor extension AnyTransition {
    /// Transition the card as a unit. A change of turns, or a question restoring
    /// the composer, must never put two copies of the conversation on screen.
    static func chatReveal(hasComposer: Bool, reduced: Bool) -> AnyTransition {
        AnyTransition.modifier(
            active: ChatExpansion(hasComposer: hasComposer, reduced: reduced, progress: 0),
            identity: ChatExpansion(hasComposer: hasComposer, reduced: reduced, progress: 1))
    }
}

/// Lay out the scroll view and field at their final size throughout the transition.
/// The composer stays at the origin of the motion as the conversation opens above it.
private struct ChatExpansion: ViewModifier, Animatable {
    let hasComposer: Bool
    let reduced: Bool
    nonisolated var progress: CGFloat

    nonisolated var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        let amount = min(1, max(0, progress))
        // The sheet and its text share a spring. Let only the rim overshoot.
        let expansion = reduced ? 1 : min(1.02, max(0, progress))
        let stretch = expansion * (1 - expansion)
        let rounding = max(0, 4 * stretch)
        // Reveal from the pill outward. The nearest words resolve first.
        let near = reduced ? amount : min(1, max(0, (amount - 0.65) / 0.30))
        let far = reduced ? amount : max(0, (amount - 0.85) / 0.15)
        content
            .geometryGroup()
            .mask {
                LinearGradient(
                    colors: [.black.opacity(near), .black.opacity(far)], startPoint: .bottom, endPoint: .top)
            }
            .scaleEffect(reduced ? 1 : max(0.65, amount), anchor: .bottom)
            .background(alignment: .bottom) {
                GeometryReader { proxy in
                    let start = Look.Voice.resting
                    // Spread first, then pull the sides in a little as the top settles.
                    let width = expansion + (0.28 + pow(amount, 6)) * stretch
                    let height = start.height + (proxy.size.height - start.height) * expansion
                    let radius = min(height / 2, PillShape.cardRadius + 32 * rounding * rounding)
                    ChatCardGlass(hasComposer: hasComposer, radius: radius, tintOpacity: 1 - 0.12 * rounding * rounding)
                        .frame(
                            width: start.width + (ChatCardGlass.width - start.width) * width,
                            height: height
                        )
                        .opacity(reduced ? amount : min(1, amount * 5))
                        .position(x: proxy.size.width / 2, y: proxy.size.height - height / 2)
                }
            }
            // Progress is already interpolated. A second animation here would
            // leave the text and its hit targets trailing the moving glass.
            .animation(nil, value: progress)
    }
}
