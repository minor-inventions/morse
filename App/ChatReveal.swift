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
        GeometryReader { pill in
            if reduced {
                // Keep the backing under the label throughout the crossfade.
                if progress < 1 { surface(in: pill.size, at: 0).opacity(1 - progress) }
                if progress > 0 { surface(in: pill.size, at: 1).opacity(progress) }
            } else {
                surface(in: pill.size, at: progress)
            }
        }
        .animation(nil, value: progress)
        .allowsHitTesting(false)
    }

    private var pillTint: CGFloat {
        if stage.face == .key { return 0.76 }
        if stage.surface == .faint { return 0.64 }
        // A running task can open chat and return to a strip of white text.
        if #available(macOS 26, *) { return 0.58 }
        return 0.94
    }

    @ViewBuilder private func surface(in pill: CGSize, at amount: CGFloat) -> some View {
        if amount <= 0 && (stage.pill != .idle || stage.landed) {
            PillSurface(stage: stage)
        } else {
            let reveal = ChatReveal(progress: amount)
            let size = reveal.size(from: pill, to: chat.size)
            ChatCardGlass(
                hasComposer: chat.hasComposer,
                radius: reveal.radius(height: size.height, resting: PillShape.cardRadius),
                reveal: reveal, pillTint: pillTint
            )
            .frame(width: size.width, height: size.height)
            .position(x: pill.width / 2, y: pill.height - size.height / 2)
        }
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
