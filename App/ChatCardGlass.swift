import SwiftUI

/// A dark reading surface that clears towards the bottom of the composer.
/// Reduce Transparency and Increase Contrast keep the entire card opaque.
struct ChatCardGlass: View {
    nonisolated static let width: CGFloat = 400
    /// How wide the conversation's words run inside it.
    static let textWidth: CGFloat = width - 2 * Look.Space.x20
    let hasComposer: Bool
    let radius: CGFloat
    let tintOpacity: CGFloat
    @Environment(\.solidAssistantControls) private var solid

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        Group {
            if solid {
                shape.fill(Look.capsule)
            } else if #available(macOS 26, *) {
                ChatLens(radius: radius)
                    .environment(\.appearsActive, true)
                    .overlay { tint.opacity(tintOpacity).clipShape(shape) }
                    .overlay {
                        shape.strokeBorder(
                            LinearGradient(
                                stops: [
                                    .init(color: .clear, location: 0.76),
                                    .init(color: .white.opacity(0.34), location: 1),
                                ], startPoint: .top, endPoint: .bottom), lineWidth: 0.75)
                    }
            } else {
                tint.opacity(tintOpacity).clipShape(shape).background(.thinMaterial, in: shape)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .environment(\.colorScheme, .dark)
    }

    private var tint: LinearGradient {
        // Keep the transcript dark even when it fills the card without a composer.
        let bottom = hasComposer ? 0.19 : 0.68
        return LinearGradient(
            stops: [
                .init(color: .black, location: 0.51),
                .init(color: .black.opacity(0.975), location: 0.67),
                .init(color: .black.opacity(0.91), location: 0.78),
                .init(color: .black.opacity(0.72), location: 0.88),
                .init(color: .black.opacity(hasComposer ? 0.50 : 0.70), location: 0.95),
                .init(color: .black.opacity(bottom), location: 1),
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
