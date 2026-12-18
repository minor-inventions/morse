import MorseShell
import SwiftUI

/// The same backing stays mounted while the pill's face gives way to the chat.
/// The measured capsule keeps animating independently if clicked partway through hover.
struct PillBackdrop: View, Animatable {
    let stage: PillStage
    let chat: ChatLayout
    let reduced: Bool
    nonisolated var progress: CGFloat

    nonisolated var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        let reveal = ChatReveal(progress: reduced && progress > 0 ? 1 : progress)
        GeometryReader { pill in
            if progress <= 0 && (stage.pill != .idle || stage.landed) {
                PillSurface(stage: stage)
            } else {
                let size = reveal.size(from: pill.size, to: chat.size)
                ChatCardGlass(
                    hasComposer: chat.hasComposer,
                    radius: reveal.radius(height: size.height, resting: PillShape.cardRadius),
                    reveal: reveal, hovering: stage.face == .key
                )
                .frame(width: size.width, height: size.height)
                .opacity(reduced && progress > 0 ? progress : 1)
                .position(x: pill.size.width / 2, y: pill.size.height - size.height / 2)
            }
        }
        .animation(nil, value: progress)
        .allowsHitTesting(false)
    }
}

/// Keep the last measured height for closing, even after the field has disappeared.
struct ChatLayout: Equatable {
    let size: CGSize
    let hasComposer: Bool
}

@MainActor struct ChatMotion {
    let reduced: Bool
    let open: Animation
    let close: Animation

    init(motion: Pill.Motion) {
        reduced = motion.shape == nil
        open = reduced ? motion.content.animation : .spring(duration: 0.52 * PillPanel.slowdown, bounce: 0.18)
        close = reduced ? motion.content.animation : .spring(duration: 0.44 * PillPanel.slowdown, bounce: 0.18)
    }

    func contents(pill: Bool) -> AnyTransition {
        let change = AnyTransition.modifier(
            active: ChatContents(reduced: reduced, pill: pill, progress: pill ? 1 : 0),
            identity: ChatContents(reduced: reduced, pill: pill, progress: pill ? 0 : 1))
        return .asymmetric(
            insertion: change.animation(pill ? close : open),
            removal: change.animation(pill ? open : close))
    }
}

/// The field lays out at its final size immediately so it can accept keystrokes.
/// The words nearest the pill resolve first, as the glass darkens behind them.
private struct ChatContents: ViewModifier, Animatable {
    let reduced: Bool
    let pill: Bool
    nonisolated var progress: CGFloat

    nonisolated var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        let reveal = ChatReveal(progress: progress)
        if reduced {
            content.opacity(pill ? 1 - progress : progress)
        } else if pill {
            content.opacity(reveal.pillOpacity)
        } else {
            content
                .geometryGroup()
                .mask {
                    LinearGradient(
                        colors: [.black.opacity(reveal.nearOpacity), .black.opacity(reveal.farOpacity)],
                        startPoint: .bottom, endPoint: .top)
                }
                .scaleEffect(reveal.contentScale, anchor: .bottom)
                .animation(nil, value: progress)
        }
    }
}
