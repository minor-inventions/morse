import MorseCore
import SwiftUI

/// The material stays behind the moving face. Its view identity and size belong
/// to the capsule, so fresh microphone samples never rebuild the glass.
struct PillSurface: View {
    let stage: PillStage
    @Environment(\.solidAssistantControls) private var solid
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var surface: Pill.Surface { stage.surface }

    /// These faces can start a take. Finishing hands-free keeps the glass steady.
    private var interactive: Bool {
        !reduceMotion && (stage.face == .key || stage.face == .hint || stage.face == .lockNote)
    }

    var body: some View {
        material.background {
            if stage.showsGlow(solid: solid) {
                // Keep both strokes concentric and inside the panel’s 8 pt shadow allowance.
                ZStack {
                    PillShape().stroke(Look.voiceGlow.opacity(Look.Voice.outerOpacity), lineWidth: Look.Space.x6)
                        .blur(radius: Look.Space.x4)
                    PillShape().stroke(Look.voiceGlow.opacity(Look.Voice.innerOpacity), lineWidth: Look.Space.x2)
                        .blur(radius: Look.Space.x2)
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
        }
    }

    @ViewBuilder private var material: some View {
        if solid {
            PillShape().inset(by: 1)
                .fill(surface == .frosted ? .white : Look.capsule)
                .background(edge, in: PillShape())
        } else if #available(macOS 26, *) {
            // The panel is never key, so macOS can mute the system glass tint.
            // Keep the contrast layer inside the rim, below the white voice bars.
            PillShape().inset(by: 1)
                .fill(tint)
                .glassEffect(.regular.interactive(interactive), in: PillShape())
                .environment(\.colorScheme, surface == .frosted ? .light : .dark)
                .environment(\.appearsActive, true)
        } else {
            PillShape()
                .fill(fill)
                .background(.thinMaterial, in: PillShape())
                .overlay(PillShape().strokeBorder(edge.opacity(0.25), lineWidth: 0.5).clipShape(PillShape()))
                .shadow(color: .black.opacity(surface == .solid ? 0.25 : 0), radius: 6, y: 3)
        }
    }

    private var edge: Color { surface == .frosted ? .black : .white }

    private var tint: Color {
        switch surface {
        case .faint: .black.opacity(0.22)
        case .frosted: .white.opacity(0.58)
        case .solid: .black.opacity(0.58)
        }
    }

    private var fill: Color {
        switch surface {
        case .faint: .black.opacity(0.28)
        case .frosted: .white.opacity(0.35)
        case .solid: Look.capsule.opacity(0.94)
        }
    }
}

/// The pill's outline: a capsule, which becomes the card's rounded corners once it's taller
/// than 52 pt. Read from the size as drawn, so the capsule opening into the card is one shape
/// changing, never a swap.
struct PillShape: InsettableShape {
    var inset: CGFloat = 0

    /// The card's corners, and the most a capsule's ends round.
    static let cardRadius: CGFloat = 26

    func path(in rect: CGRect) -> Path {
        let radius = max(0, min(rect.height / 2, Self.cardRadius) - inset)
        return RoundedRectangle(cornerRadius: radius, style: .circular).path(in: rect.insetBy(dx: inset, dy: inset))
    }

    func inset(by amount: CGFloat) -> PillShape {
        PillShape(inset: inset + amount)
    }
}
