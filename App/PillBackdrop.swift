import MorseShell
import SwiftUI

/// What the pill is made of, as big as `PillSizing` says it is right now.
struct PillBackdrop: View {
    let stage: PillStage
    /// Nothing waits, so at rest it lets most of the screen through.
    let quiet: Bool
    let pill: CGSize
    let scene: Lit.Scene
    /// The newest sound, 0...1.
    let sound: Double
    @Environment(\.lit) private var lit

    private var corner: CGFloat { min(pill.height / 2, PillShape.cardRadius) }

    var body: some View {
        Group {
            if lit != nil {
                LitClock(scene: scene, sound: sound) { glass($0) }
            } else if stage.pill != .idle || stage.landed {
                PillSurface(stage: stage)
            } else {
                plain
            }
        }
        .frame(width: pill.width, height: pill.height)
        .allowsHitTesting(false)
    }

    /// The same glass and light as the notch, all the way round. Asleep, the pill has no light and thinner black.
    @ViewBuilder private func glass(_ frame: LitFrame) -> some View {
        if stage.surface == .frosted {
            PillSurface(stage: stage)
        } else {
            let solid = max(pill.height * 0.6, pill.height - 20)
            let rest = quiet ? 0.4 : 0.78, top = rest + (1 - rest) * frame.mood.awake
            ZStack(alignment: .top) {
                LitLens(corner: corner, bend: min(LitLens.bend, pill.height / 3))
                    .frame(width: pill.width, height: pill.height)
                RoundedRectangle(cornerRadius: corner, style: .continuous)
                    .fill(LitLens.smoke(top, from: solid, in: pill.height, to: min(top, LitLens.floor)))
                    .frame(width: pill.width, height: pill.height)
                LitGlow(
                    size: pill, corner: corner, solid: solid, lit: frame.mood.awake, away: 120, above: 120,
                    frame: frame)
            }
            .frame(width: pill.width, height: pill.height, alignment: .top)
            .transaction { $0.animation = nil }
        }
    }

    /// At rest with Reduce Transparency or Increase Contrast: opaque, with a plain outline.
    private var plain: some View {
        let shape = RoundedRectangle(cornerRadius: corner, style: .continuous)
        return shape.fill(Look.capsule)
            .overlay { shape.strokeBorder(.white, lineWidth: 1) }
            .background { shape.fill(.black.opacity(0.12)).blur(radius: 2).offset(y: 1) }
            .accessibilityHidden(true)
            .environment(\.colorScheme, .dark)
    }
}

/// Interpolates the capsule's size: a `GeometryReader` hands over only where it ends, so the black would jump
/// there and leave the words outside it.
struct PillSizing<Content: View>: View, Animatable {
    nonisolated var size: CGSize
    @ViewBuilder let content: (CGSize) -> Content

    nonisolated var animatableData: CGSize.AnimatableData {
        get { size.animatableData }
        set { size.animatableData = newValue }
    }

    var body: some View { content(size) }
}
