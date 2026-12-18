import MorseShell
import SwiftUI

/// The one card behind the conversation and the composer, after Siri's answer card: dark
/// Liquid Glass whatever the Mac's appearance, lightest at the top and darkest at the bottom,
/// where the composer is, with the pill's card corners (`PillShape.cardRadius`). Earlier
/// systems tint a material instead; Reduce Transparency and Increase Contrast make it solid.
struct ChatCardGlass: View {
    static let width: CGFloat = 400
    /// How wide the conversation's words run inside it.
    static let textWidth: CGFloat = width - 2 * Look.Space.x20
    @Environment(\.solidAssistantControls) private var solid

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: PillShape.cardRadius, style: .continuous)
        Group {
            if solid {
                shape.fill(Look.capsule)
            } else if #available(macOS 26, *) {
                tint.clipShape(shape.inset(by: 1))
                    .glassEffect(.regular, in: shape)
                    .environment(\.appearsActive, true)
            } else {
                tint.clipShape(shape).background(.thinMaterial, in: shape)
            }
        }
        .environment(\.colorScheme, .dark)
        .frame(width: Self.width)
    }

    private var tint: LinearGradient {
        LinearGradient(colors: [.black.opacity(0.35), .black.opacity(0.8)], startPoint: .top, endPoint: .bottom)
    }
}

/// How your words and Morse's differ on the card, with no accent color: yours a light pill
/// with dark words, like the send arrow; Morse's plain white text.
enum CardVoices {
    static let yourFill = Look.capsuleInk.opacity(0.92)
    static let yourInk = Look.capsule
    static let morseInk = Look.capsuleInk
}

@MainActor extension AnyTransition {
    /// The card coming and going, as Siri's answer card does: fading in while it grows a
    /// little from the edge it's anchored to, here the bottom, where the pill is. Reduce
    /// Motion: a fade only.
    static func cardRise(_ motion: Pill.Motion) -> AnyTransition {
        let hidden = CardRise(opacity: 0, scale: motion.scale)
        let shown = CardRise(opacity: 1, scale: 1)
        return .asymmetric(
            insertion: .modifier(active: hidden, identity: shown).animation(motion.content.animation),
            removal: .modifier(active: hidden, identity: shown).animation(motion.leave.animation))
    }
}

private struct CardRise: ViewModifier {
    let opacity: Double
    let scale: Double

    func body(content: Content) -> some View {
        content.opacity(opacity).scaleEffect(scale, anchor: .bottom)
    }
}
