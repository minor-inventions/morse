import AppKit
import SwiftUI

/// Morse's design tokens: native chrome and controls, warm paper and ink inside the window
/// (ADRs 0007, 0011 and 0061). Views take every color, font, space and corner from here;
/// `just guards` counts the literals that don't (`scripts/design-literals.txt`).
enum Look {
    // MARK: Color roles. Light, dark, and each with Increase Contrast.

    static let paper = color(Tone(0xFBF9F4), Tone(0x1C1B19))
    /// An object on the page: cards, tips, key caps, fields.
    static let paper2 = color(Tone(0xF1EDE4), Tone(0x302E29), Tone(0xECE7DC), Tone(0x36332D))
    /// Text people read.
    static let ink = color(Tone(0x23211D), Tone(0xF1EDE4), Tone(0x0E0D0B), Tone(0xFFFFFF))
    /// Metadata, notes, hints, placeholders, inactive symbols.
    static let quiet = color(Tone(0x686156), Tone(0xB4ACA0), Tone(0x463F36), Tone(0xDED9D0))
    /// Hairlines and edges. Solid with Increase Contrast.
    static let rule = color(Tone(0x23211D, 0.16), Tone(0xF1EDE4, 0.16), Tone(0x463F36), Tone(0xDED9D0))
    /// A row or plain button under the pointer.
    static let hover = color(Tone(0x23211D, 0.06), Tone(0xF1EDE4, 0.06), Tone(0x23211D, 0.10), Tone(0xF1EDE4, 0.12))
    /// The row the keyboard or a click picked.
    static let selected = color(
        Tone(0x23211D, 0.09), Tone(0xF1EDE4, 0.09), Tone(0x23211D, 0.16), Tone(0xF1EDE4, 0.18))
    /// The dark capsule, opaque: the pill's solid surface (Reduce Transparency, Increase
    /// Contrast); with some transparency, the pill's pre-26 fallback and the label under a mark.
    static let capsule = color(Tone(0x211F1B), Tone(0x211F1B))
    /// Only the action that moves you forward, as a fill. Paper on it is 8.1:1 and 6.4:1.
    static let accent = color(Tone(0x2D4A8A), Tone(0x3F5A99), Tone(0x223A70), Tone(0x3A548F))
    /// The accent as text, such as a plain button in a tip (7.9:1 on dark paper).
    static let accentText = color(Tone(0x2D4A8A), Tone(0x9AB0E3), Tone(0x223A70), Tone(0xB4C6EE))
    /// Problem text and failed states. Always with words that say what's wrong.
    static let danger = color(Tone(0xB3261E), Tone(0xFF7B6E), Tone(0x8C1A14), Tone(0xFF9C92))
    /// A symbol that needs attention.
    static let warning = color(Tone(0x8A5A00), Tone(0xF0B54A), Tone(0x6B4600), Tone(0xF6C873))
    /// A passed check.
    static let success = color(Tone(0x27702F), Tone(0x6FCF83), Tone(0x1D5A24), Tone(0x93DFA3))

    /// The window's page.
    static var surface: some View { PageSurface() }

    // MARK: Type. macOS text styles only, so Morse follows the system text size.

    /// Home's top line and the big numbers.
    static let hero = Font.largeTitle.weight(.semibold)
    static let heroTracking: CGFloat = -0.4
    /// The sidebar's app name.
    static let display = Font.title.weight(.semibold)
    static let displayTracking: CGFloat = -0.45
    static let pageTitle = Font.title2.weight(.semibold)
    static let section = Font.title3.weight(.semibold)
    /// What you said: history text and answers.
    static let reading = Font.title3
    static let readingLeading: CGFloat = 3
    static let body = Font.body
    static let bodyStrong = Font.headline
    /// A small header over a day or a side column, in `quiet`, sentence case.
    static let label = Font.callout.weight(.semibold)
    static let callout = Font.callout
    /// A row's app and time.
    static let meta = Font.subheadline
    /// Key hints in the pill. Nothing smaller.
    static let caption = Font.caption.weight(.semibold)
    static let code = Font.callout.monospaced()
    /// Home's top line. Moves to `hero` with Home's migration.
    static let homeLine = Font.system(size: 24, weight: .semibold)

    // MARK: Space, corners and sizes

    /// The spacing scale: 2, then steps of 4.
    enum Space {
        static let x2: CGFloat = 2
        static let x4: CGFloat = 4
        static let x6: CGFloat = 6
        static let x8: CGFloat = 8
        static let x12: CGFloat = 12
        static let x16: CGFloat = 16
        static let x20: CGFloat = 20
        static let x24: CGFloat = 24
        static let x32: CGFloat = 32
    }

    /// Corners. A shape inside another is concentric: outer radius minus the padding between.
    enum Radius {
        /// A word's highlight.
        static let xs: CGFloat = 3
        /// Hover and selection, key caps, chips, compact fields.
        static let sm: CGFloat = 6
        /// Fields, tips, code blocks, cards with controls.
        static let md: CGFloat = 10
        /// Grouped boxes.
        static let lg: CGFloat = 14
        /// Floating glass panels.
        static let xl: CGFloat = 22
    }

    /// Menu-like rows (sidebar button, popover, switcher) and rows with a subtitle.
    enum Row {
        static let inset: CGFloat = 10
        static let compact: CGFloat = 28
        static let regular: CGFloat = 44
    }

    /// The smallest clickable symbol.
    static let hitTarget: CGFloat = 22

    // MARK: Page layout

    static let pageInset: CGFloat = Space.x32
    static let pageTop: CGFloat = Space.x20
    /// Setup scrolls independently below the Mac's standard window buttons.
    static let windowControlsInset: CGFloat = 36
    /// Where page headings start below the window buttons (Settings window).
    static let headerTop: CGFloat = Space.x32
    static let headerHeight: CGFloat = 30
    /// Pages with toolbar controls start below them.
    static let toolbarClearance: CGFloat = 60
    /// The sidebar title sits lower than page headings, clear of the window buttons.
    static let sidebarTitleTop: CGFloat = 36
    /// The same, where the window's toolbar makes the sidebar run up to the window's top.
    static let toolbarSidebarTitleTop: CGFloat = 56
    static let sidebarTitleBottom: CGFloat = Space.x20
    static let pageWidth: CGFloat = 680
    static let formMargin: CGFloat = Space.x20
    static let setupWidth: CGFloat = 960

    /// A narrow detail column needs the full space inside the native form margins.
    static func inset(for width: CGFloat) -> CGFloat {
        width < 400 ? formMargin : pageInset
    }

    struct Tone {
        let hex: Int
        let alpha: CGFloat
        init(_ hex: Int, _ alpha: CGFloat = 1) {
            self.hex = hex
            self.alpha = alpha
        }
    }

    /// A color for each appearance. Increase Contrast falls back to the plain value.
    private static func color(_ light: Tone, _ dark: Tone, _ lightContrast: Tone? = nil, _ darkContrast: Tone? = nil)
        -> Color
    {
        Color(
            nsColor: NSColor(name: nil) { appearance in
                let match = appearance.bestMatch(from: [
                    .aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua,
                ])
                let tone: Tone
                if match == .darkAqua {
                    tone = dark
                } else if match == .accessibilityHighContrastAqua {
                    tone = lightContrast ?? light
                } else if match == .accessibilityHighContrastDarkAqua {
                    tone = darkContrast ?? dark
                } else {
                    tone = light
                }
                return NSColor(
                    srgbRed: CGFloat(tone.hex >> 16 & 0xFF) / 255, green: CGFloat(tone.hex >> 8 & 0xFF) / 255,
                    blue: CGFloat(tone.hex & 0xFF) / 255, alpha: tone.alpha)
            })
    }
}

/// The page: the system text background washed with paper, or plain with Increase Contrast.
struct PageSurface: View {
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        Color(nsColor: .textBackgroundColor).overlay(Look.paper.opacity(contrast == .increased ? 0 : 0.4))
    }
}
