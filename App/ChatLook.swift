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
    /// One Liquid Glass sheet behind the whole conversation and the card, from below the
    /// panel's bottom edge up, wider than the card, its top and sides feathered; the bubbles
    /// keep their dark glass on it.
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

/// One Liquid Glass sheet behind the conversation and the card, in the Mac's own appearance.
/// It runs past the panel's bottom edge, so the window cuts it off there: the blur starts at
/// the very bottom, under the card, with no strip or rim. Its top fades in over `fade` points
/// and its sides over `side`, so neither shows an edge; the bottom never fades.
struct ChatGlassSheet: View {
    /// From the chat's top to the panel's bottom edge, as wide as the panel.
    let size: CGSize
    static let fade: CGFloat = 64
    /// Wide enough that the blur is whole 28 pt past the card's sides, then thins out to the
    /// panel's edge 60 pt out.
    static let side: CGFloat = 32
    /// How far it runs past the panel's bottom edge, out of sight.
    static let below: CGFloat = 24

    var body: some View {
        if #available(macOS 26, *), Self.rim {
            // Fallback, should the mask keep the glass from drawing: a glass sheet with
            // rounded top corners and its own rim, just inside the panel's sides.
            let shape = UnevenRoundedRectangle(topLeadingRadius: 28, topTrailingRadius: 28, style: .continuous)
            Color.clear
                .frame(width: size.width - 2 * Self.rimInset, height: size.height + Self.below)
                .glassEffect(.regular, in: shape)
                .environment(\.appearsActive, true)
                .environment(\.colorScheme, Self.scheme)
                .frame(width: size.width)
        } else if #available(macOS 26, *) {
            let height = size.height + Self.below
            Color.clear
                .frame(width: size.width, height: height)
                .glassEffect(.regular, in: Rectangle())
                .environment(\.appearsActive, true)
                .environment(\.colorScheme, Self.scheme)
                .mask {
                    feather(Self.fade / height, from: .top, to: .bottom, both: false)
                        .mask(feather(Self.side / size.width, from: .leading, to: .trailing, both: true))
                }
        }
    }

    /// Clear at `from`, solid after `part` of the way; at both ends when `both`.
    private func feather(_ part: CGFloat, from: UnitPoint, to: UnitPoint, both: Bool) -> LinearGradient {
        let part = min(part, 0.5)
        let end: [Gradient.Stop] =
            both ? [.init(color: .black, location: 1 - part), .init(color: .clear, location: 1)] : []
        return LinearGradient(
            stops: [.init(color: .clear, location: 0), .init(color: .black, location: part)] + end,
            startPoint: from, endPoint: to)
    }

    /// Debug runs ask for the fallback with MORSE_SHEET_EDGE=rim.
    private static var rim: Bool {
        #if DEBUG
            return ProcessInfo.processInfo.environment["MORSE_SHEET_EDGE"] == "rim"
        #else
            return false
        #endif
    }
    private static let rimInset: CGFloat = 12

    @MainActor private static var scheme: ColorScheme {
        HazeLayer.appearance?.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? .dark : .light
    }
}
