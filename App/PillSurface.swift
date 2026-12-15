import MorseCore
import SwiftUI

/// The material stays behind the moving face. Its view identity and size belong
/// to the capsule, so fresh microphone samples never rebuild the glass.
struct PillSurface: View {
    let stage: PillStage
    @Environment(\.solidAssistantControls) private var solid
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var surface: Pill.Surface { stage.surface }

    /// Only these three faces are buttons across the whole capsule. Listening
    /// is click-through, and the stop button has its own, smaller hit area.
    private var interactive: Bool {
        !reduceMotion && (stage.face == .key || stage.face == .hint || stage.face == .lockNote)
    }

    var body: some View {
        material.background {
            if !solid && stage.face == .speaking {
                // Keep both strokes concentric and inside the panel’s 8 pt shadow allowance.
                ZStack {
                    Capsule().stroke(Look.voiceGlow.opacity(0.65), lineWidth: Look.Space.x6)
                        .blur(radius: Look.Space.x4)
                    Capsule().stroke(Look.voiceGlow.opacity(0.8), lineWidth: Look.Space.x2)
                        .blur(radius: Look.Space.x2)
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
        }
    }

    @ViewBuilder private var material: some View {
        if solid {
            Capsule().inset(by: 1)
                .fill(surface == .frosted ? .white : Look.capsule)
                .background(edge, in: Capsule())
        } else if #available(macOS 26, *) {
            // The panel is never key, so macOS can mute the system glass tint.
            // Keep the contrast layer inside the rim, below the white voice bars.
            Capsule().inset(by: 1)
                .fill(tint)
                .glassEffect(.regular.interactive(interactive), in: Capsule())
                .environment(\.colorScheme, surface == .frosted ? .light : .dark)
                .environment(\.appearsActive, true)
        } else {
            Capsule()
                .fill(fill)
                .background(.thinMaterial, in: Capsule())
                .overlay(Capsule().strokeBorder(edge.opacity(0.25), lineWidth: 0.5).clipShape(Capsule()))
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
