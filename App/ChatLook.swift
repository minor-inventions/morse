import AppKit
import MorseCore
import SwiftUI

/// How the chat sits over what's behind it, while Sree picks one. Debug runs choose with
/// MORSE_CHAT_LOOK=haze|glass|clear|sheet|card; everything else gets the haze.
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
    /// One dark Liquid Glass card holds the conversation and the composer, as Siri's answer
    /// card does: your requests as small pills, Morse's replies as plain text, the message
    /// field an inset capsule at the bottom (`ChatCardGlass`).
    case card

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

/// The one glass card behind the conversation and the composer, in `ChatLook.card`: dark
/// Liquid Glass whatever the Mac's appearance, darkest at the top and opening up lower down,
/// with the card's corners. Debug runs set the tint's top and bottom with
/// MORSE_CARD_TINT=0.75,0.35.
struct ChatCardGlass: View {
    /// The card's width: the compose card's.
    static let width: CGFloat = 400
    /// How wide the conversation's words run inside it.
    static let textWidth: CGFloat = width - 2 * Look.Space.x20

    var body: some View {
        if #available(macOS 26, *) {
            let shape = RoundedRectangle(cornerRadius: PillShape.cardRadius, style: .continuous)
            LinearGradient(
                colors: [.black.opacity(Self.tint.top), .black.opacity(Self.tint.bottom)],
                startPoint: .top, endPoint: .bottom
            )
            .clipShape(shape.inset(by: 1))
            .glassEffect(.regular, in: shape)
            .environment(\.appearsActive, true)
            .environment(\.colorScheme, .dark)
            .frame(width: Self.width)
        }
    }

    private static var tint: (top: Double, bottom: Double) {
        #if DEBUG
            let asked = (ProcessInfo.processInfo.environment["MORSE_CARD_TINT"] ?? "")
                .split(separator: ",").compactMap { Double($0) }
            if asked.count == 2 { return (asked[0], asked[1]) }
        #endif
        return (0.75, 0.35)
    }
}

/// The composer in `ChatLook.card`, after Siri's: one capsule field. Empty, a round mic sits
/// beside it; with words in it, a round send arrow takes the mic's place inside the field. No
/// accent color anywhere: the caret is white, the arrow dark on a white circle.
struct ComposeRow<Field: View>: View {
    let field: Field
    let compose: Pill.Compose
    let hasText: Bool
    let dictationKey: String
    let dictate: () -> Void
    let send: () -> Void

    var body: some View {
        HStack(spacing: Look.Space.x8) {
            HStack(spacing: Look.Space.x8) {
                field.tint(Look.capsuleInk)
                if hasText { sendButton }
            }
            .padding(.leading, Look.Space.x16)
            .padding(.trailing, hasText ? Look.Space.x4 : Look.Space.x16)
            .frame(height: Self.fieldHeight)
            .background(Color.white.opacity(0.08), in: Capsule())
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.14), lineWidth: 0.5))
            if !hasText { micButton }
        }
        .padding(.horizontal, Look.Space.x12)
        .frame(width: ChatCardGlass.width, height: Self.height)
    }

    private var sendButton: some View {
        Button(action: send) {
            Image(systemName: "arrow.up")
                .font(Look.calloutBold)
                .foregroundStyle(Look.capsule)
                .frame(width: Self.sendSize, height: Self.sendSize)
                .background(Look.capsuleInk, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Send")
    }

    /// Dictates into the card, hands-free: click to start, click again to finish.
    private var micButton: some View {
        Button(action: dictate) {
            Image(systemName: Self.micSymbol(compose))
                .font(Look.callout)
                .foregroundStyle(compose == .listening ? Look.recording : Look.capsuleInk.opacity(0.85))
                .frame(width: Self.fieldHeight, height: Self.fieldHeight)
                .background(Color.white.opacity(0.08), in: Circle())
                .overlay(Circle().strokeBorder(Color.white.opacity(0.14), lineWidth: 0.5))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(compose == .listening ? "Finish dictating" : "Dictate")
        .help(dictationKey.isEmpty ? "Dictate" : "Dictate (\(dictationKey))")
    }

    private static func micSymbol(_ compose: Pill.Compose) -> String {
        switch compose {
        case .ready: "mic.fill"
        case .listening: "waveform"
        case .working: "ellipsis"
        }
    }

    private static var fieldHeight: CGFloat { 36 }
    private static var sendSize: CGFloat { 28 }
    static var height: CGFloat { 60 }
}

/// How your words and Morse's differ in the glass card, while Sree picks (Debug:
/// MORSE_CARD_YOU=light|tint). Neither uses blue.
enum CardVoices: String {
    /// Yours a light pill with dark words, like the send arrow; Morse's plain white text.
    case light
    /// Yours a dark warm pill with white words; Morse's in a warm off-white.
    case tint

    static var current: CardVoices {
        #if DEBUG
            if let asked = ProcessInfo.processInfo.environment["MORSE_CARD_YOU"].flatMap(CardVoices.init) {
                return asked
            }
        #endif
        return .light
    }

    var yourFill: Color { self == .light ? Look.capsuleInk.opacity(0.92) : Look.capsule.opacity(0.85) }
    var yourInk: Color { self == .light ? Look.capsule : Look.capsuleInk }
    var morseInk: Color { self == .light ? Look.capsuleInk : Look.tapeMark }
}

/// The card has no blue (Sree): on it the run's working dot and bars are white, and a
/// button you'd press is white with dark words, like the send arrow. Other looks keep the
/// accent.
enum CardInk {
    private static var card: Bool { ChatLook.current == .card }
    static var working: Color { card ? Look.capsuleInk : Look.accentText }
    static var prominentFill: Color { card ? Look.capsuleInk : Look.accent }
    static var prominentInk: Color { card ? Look.capsule : Look.capsuleInk }
}

@MainActor extension AnyTransition {
    /// `ChatLook.card` coming and going, as Siri's answer card does: fading in while it grows a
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
