import MorseShell
import SwiftUI

/// The chat card with Reduce Transparency or Increase Contrast: opaque, with a plain outline.
/// `PillBackdrop` draws the glass one.
struct ChatCardGlass: View {
    nonisolated static let width: CGFloat = 400
    /// How wide the conversation's words run inside it.
    static let textWidth: CGFloat = width - 2 * Look.Space.x20
    let radius: CGFloat
    let reveal: ChatReveal

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        shape.fill(Look.capsule)
            .overlay { shape.strokeBorder(.white.opacity(1 - reveal.tint), lineWidth: 1) }
            .background {
                // Fitted to Siri's answer card.
                let shadow = reveal.shadow
                shape.fill(.black.opacity(0.12 + 0.28 * shadow))
                    .blur(radius: 2 + 18 * shadow)
                    .offset(y: 1 + 17 * shadow)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .environment(\.colorScheme, .dark)
    }
}

/// How your words and Morse's differ on the card, with no accent color: yours a light pill
/// with dark words, like the send arrow; Morse's plain white text.
enum CardVoices {
    static let yourFill = Look.capsuleInk.opacity(0.92)
    static let yourInk = Look.capsule
    static let morseInk = Look.capsuleInk
}
