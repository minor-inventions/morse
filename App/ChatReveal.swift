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
/// The sides lead the top on opening and follow it on the way back.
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
        let expansion = reduced ? 1 : amount
        let ink = reduced ? amount : max(0, (amount - 0.70) / 0.30)
        content
            .geometryGroup()
            .opacity(ink)
            .scaleEffect(max(0.70, expansion), anchor: .bottom)
            .background(alignment: .bottom) {
                GeometryReader { proxy in
                    let start = Look.Voice.resting
                    let width = expansion * (2 - expansion)
                    let height = start.height + (proxy.size.height - start.height) * expansion
                    ChatCardGlass(hasComposer: hasComposer)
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
