import MorseShell
import SwiftUI

/// The same backing stays mounted while the pill's face gives way to the chat.
/// The measured capsule keeps animating independently if clicked partway through hover.
struct PillBackdrop: View, Animatable {
    let stage: PillStage
    /// Nothing waits, so at rest it lets most of the screen through.
    let quiet: Bool
    /// The capsule's size right now, from `PillSizing`.
    let pill: CGSize
    let chat: ChatLayout
    let reduced: Bool
    let scene: Lit.Scene
    /// The newest sound, 0...1.
    let sound: Double
    nonisolated var progress: CGFloat
    @Environment(\.lit) private var lit
    // The pill isn't forced dark, so its own scheme is the Mac's.
    @Environment(\.colorScheme) private var scheme

    /// How far the card's glass hangs below the message field.
    static let apron: CGFloat = 8

    nonisolated var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        if lit != nil {
            LitClock(scene: scene, sound: sound) { frame in
                surfaces { size, amount in glass(in: size, at: amount, frame) }
            }
        } else {
            surfaces { size, amount in surface(in: size, at: amount) }
        }
    }

    private func surfaces(@ViewBuilder _ surface: @escaping (CGSize, CGFloat) -> some View) -> some View {
        ZStack {
            if reduced {
                // Keep the backing under the label throughout the crossfade.
                if progress < 1 { surface(pill, 0).opacity(1 - progress) }
                if progress > 0 { surface(pill, 1).opacity(progress) }
            } else {
                surface(pill, progress)
            }
        }
        .frame(width: pill.width, height: pill.height)
        .animation(nil, value: progress)
        .allowsHitTesting(false)
    }

    /// The same glass and light as the notch, all the way round. Asleep, the pill has no light and thinner black.
    @ViewBuilder private func glass(in pill: CGSize, at amount: CGFloat, _ frame: LitFrame) -> some View {
        if amount <= 0, stage.surface == .frosted {
            PillSurface(stage: stage)
        } else {
            let reveal = ChatReveal(progress: amount), apron = Self.apron * reveal.tint
            let card = reveal.size(from: pill, to: chat.size)
            let size = CGSize(width: card.width, height: card.height + apron)
            let corner = reveal.radius(
                height: size.height, resting: PillShape.cardRadius + (Self.apron + 2) * reveal.tint)
            // Behind the field, which is solid, or below the last of the words.
            let small = max(size.height * 0.6, size.height - 20)
            let resting = small + (size.height - apron - (chat.hasComposer ? 58 : 20) - small) * reveal.tint
            // In Light Mode a chat keeps less clear glass at the bottom, so a bright window doesn't wash out the composer.
            let light = scheme == .light ? reveal.tint : 0
            let solid = min(size.height, resting + LitLens.lightDrop * light)
            let shell = RoundedRectangle(cornerRadius: corner, style: .continuous)
            let rest = quiet ? 0.4 : 0.78
            ZStack(alignment: .top) {
                LitLens(corner: corner, bend: min(LitLens.bend, size.height / 3))
                    .frame(width: size.width, height: size.height)
                shell.fill(
                    LitLens.smoke(
                        rest + (1 - rest) * max(frame.mood.awake, reveal.tint), from: solid, in: size.height,
                        to: LitLens.floor + LitLens.lightChat * light)
                )
                .frame(width: size.width, height: size.height)
                // The card leaves less of the window over it.
                LitGlow(
                    size: size, corner: corner, solid: solid, lit: frame.mood.awake, away: 120,
                    above: 120 - 60 * reveal.tint, frame: frame)
            }
            .frame(width: size.width, height: size.height, alignment: .top)
            .position(x: pill.width / 2, y: pill.height + apron - size.height / 2)
            .transaction { $0.animation = nil }
        }
    }

    @ViewBuilder private func surface(in pill: CGSize, at amount: CGFloat) -> some View {
        if amount <= 0 && (stage.pill != .idle || stage.landed) {
            PillSurface(stage: stage)
        } else {
            let reveal = ChatReveal(progress: amount)
            let size = reveal.size(from: pill, to: chat.size)
            ChatCardGlass(radius: reveal.radius(height: size.height, resting: PillShape.cardRadius), reveal: reveal)
                .frame(width: size.width, height: size.height)
                .position(x: pill.width / 2, y: pill.height - size.height / 2)
        }
    }
}

/// Interpolates the capsule's size: a `GeometryReader` hands over only where it ends, so the black would jump
/// there and leave the words outside it. Apart from the chat's progress, so a size that settles while the chat
/// closes doesn't swap the chat's spring for the pill's shorter move.
struct PillSizing<Content: View>: View, Animatable {
    nonisolated var size: CGSize
    @ViewBuilder let content: (CGSize) -> Content

    nonisolated var animatableData: CGSize.AnimatableData {
        get { size.animatableData }
        set { size.animatableData = newValue }
    }

    var body: some View { content(size) }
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
