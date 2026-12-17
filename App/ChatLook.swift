import AppKit
import SwiftUI

/// How the chat sits over what's behind it, while Sree picks one. Debug runs choose with
/// MORSE_CHAT_LOOK=haze|glass|clear|sheet; everything else gets the haze.
enum ChatLook: String {
    /// Three behind-window blurs fading out upward (`ChatHaze`), under dark glass bubbles.
    case haze
    /// Nothing behind the chat. Each bubble, step and day is Liquid Glass with only a light
    /// dark tint, so the glass's own blur of what's behind shows through it.
    case glass
    /// As `glass`, with the clearer Liquid Glass: more of what's behind shows, less blurred.
    case clear
    /// One Liquid Glass sheet behind the whole conversation and the card, from the panel's
    /// bottom edge up, its top edge feathered; the bubbles keep their dark glass on it.
    case sheet

    static var current: ChatLook {
        #if DEBUG
            if let asked = ProcessInfo.processInfo.environment["MORSE_CHAT_LOOK"].flatMap(ChatLook.init) {
                return asked
            }
        #endif
        return .haze
    }

    /// The bubbles themselves are the glass: no dark fill in them, and no blur on top (a
    /// blur over glass would draw it offscreen, away from what it should show).
    var glassBubbles: Bool { self == .glass || self == .clear }
}

/// One Liquid Glass sheet, as wide as the panel and as tall as the chat and the card together,
/// down to the panel's bottom edge, in the Mac's own appearance: square at the bottom, so the blur starts there
/// with no clear strip under the card, and faded in over its top `fade` points so it has no
/// hard top edge.
struct ChatGlassSheet: View {
    let size: CGSize
    static let fade: CGFloat = 64
    static let radius: CGFloat = 28

    var body: some View {
        if #available(macOS 26, *) {
            Color.clear
                .frame(width: size.width, height: size.height)
                .glassEffect(.regular, in: Self.shape)
                .environment(\.appearsActive, true)
                .environment(\.colorScheme, Self.scheme)
                .mask {
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0),
                            .init(color: .black, location: min(Self.fade / max(size.height, 1), 1)),
                            .init(color: .black, location: 1),
                        ], startPoint: .top, endPoint: .bottom)
                }
        }
    }

    private static let shape = UnevenRoundedRectangle(
        topLeadingRadius: radius, bottomLeadingRadius: 0, bottomTrailingRadius: 0, topTrailingRadius: radius,
        style: .continuous)

    @MainActor private static var scheme: ColorScheme {
        HazeLayer.appearance?.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? .dark : .light
    }
}
