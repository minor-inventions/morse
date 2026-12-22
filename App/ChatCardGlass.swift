import MorseShell
import SwiftUI

/// The clear idle pill darkens as it opens, keeping the composer legible.
/// Reduce Transparency and Increase Contrast keep the entire card opaque.
struct ChatCardGlass: View {
    nonisolated static let width: CGFloat = 400
    /// How wide the conversation's words run inside it.
    static let textWidth: CGFloat = width - 2 * Look.Space.x20
    let hasComposer: Bool
    let radius: CGFloat
    let reveal: ChatReveal
    let pillTint: CGFloat
    @Environment(\.solidAssistantControls) private var solid

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        Group {
            if solid {
                shape.fill(Look.capsule)
                    .overlay { shape.strokeBorder(.white.opacity(1 - reveal.tint), lineWidth: 1) }
            } else if #available(macOS 26, *) {
                ChatLens(radius: radius)
                    .environment(\.appearsActive, true)
                    .overlay { tint }
                    // Keep any native glass shadow from stacking with the card's shadow.
                    .clipShape(shape)
                    .overlay {
                        shape.strokeBorder(
                            LinearGradient(
                                stops: [
                                    .init(color: .white.opacity(0.16 * (1 - reveal.tint)), location: 0.76),
                                    .init(color: .white.opacity(0.34), location: 1),
                                ], startPoint: .top, endPoint: .bottom), lineWidth: 0.75)
                    }
            } else {
                tint.clipShape(shape).background(.thinMaterial, in: shape)
                    .overlay { shape.strokeBorder(.white.opacity(0.25 * (1 - reveal.tint)), lineWidth: 0.5) }
            }
        }
        .background {
            // Fitted to Siri's answer card. Cut out the center to keep the glass clear.
            let shadow = reveal.shadow
            shape.fill(.black.opacity(0.12 + 0.28 * shadow))
                .blur(radius: 2 + 18 * shadow)
                .offset(y: 1 + 17 * shadow)
                .overlay { shape.fill(.black).blendMode(.destinationOut) }
                .compositingGroup()
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .environment(\.colorScheme, .dark)
    }

    private var tint: LinearGradient {
        func shade(_ opacity: CGFloat) -> Color {
            .black.opacity(pillTint + (opacity - pillTint) * reveal.tint)
        }
        return LinearGradient(
            stops: [
                .init(color: shade(0.77), location: 0),
                .init(color: shade(0.84), location: 0.52),
                .init(color: shade(0.90), location: 0.82),
                .init(color: shade(hasComposer ? 0.96 : 0.90), location: 1),
            ], startPoint: .top, endPoint: .bottom)
    }
}

/// How your words and Morse's differ on the card, with no accent color: yours a light pill
/// with dark words, like the send arrow; Morse's plain white text.
enum CardVoices {
    static let yourFill = Look.capsuleInk.opacity(0.92)
    static let yourInk = Look.capsule
    static let morseInk = Look.capsuleInk
}
