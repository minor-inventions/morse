import AppKit
import SwiftUI

#if canImport(MorseOverlay)
    import MorseOverlay
#endif

#if canImport(MorseCore)
    import MorseCore
#endif

/// Morse's design tokens: native glass, warm paper and ink inside
/// the window. Views take every color, font, space and corner from here;
/// `scripts/guards.sh` counts the literals that don't (`scripts/design-literals.txt`).
enum Look {
    typealias Motion = MotionDuration
    // MARK: Color roles. Light, dark, and each with Increase Contrast.

    /// The base tint and the opaque accessibility fallback.
    static let paper = color(Tone(0xFBFAF8), Tone(0x1F1E1C))
    /// An object on the page: cards, tips, key caps, fields.
    static let paper2 = color(Tone(0xF0EFED), Tone(0x2B2A28), Tone(0xE8E7E4), Tone(0x353431))
    /// Text people read.
    static let ink = color(Tone(0x21201E), Tone(0xF2F1EE), Tone(0x0E0D0B), Tone(0xFFFFFF))
    /// Metadata, notes, hints, placeholders, inactive symbols.
    static let quiet = color(Tone(0x6C6964), Tone(0xA6A39D), Tone(0x4A4742), Tone(0xD8D5CF))
    /// Slightly stronger contrast against the desktop tint behind a window.
    static let windowHint = color(Tone(0x514F4C), Tone(0xD0CFCC), Tone(0x4A4742), Tone(0xD8D5CF))
    /// One job: today, on the tape (spec #251). Never for errors.
    static let now = color(Tone(0xD63F26), Tone(0xFF5A3D))
    /// The tape's other days: ink, dimmed in dark so the numbers stay crisper than the marks.
    static let tapeMark = color(Tone(0x21201E), Tone(0xD6D2CA), Tone(0x0E0D0B), Tone(0xFFFFFF))
    static let windowLink = color(Tone(0x21201E), Tone(0xF2F1EE), Tone(0x0E0D0B), Tone(0xFFFFFF))
    /// Hairlines and edges. Solid with Increase Contrast.
    static let rule = color(Tone(0x21201E, 0.10), Tone(0xF2F1EE, 0.10), Tone(0x4A4742), Tone(0xD8D5CF))
    /// A row or plain button under the pointer.
    static let hover = color(Tone(0x21201E, 0.045), Tone(0xF2F1EE, 0.06), Tone(0x21201E, 0.10), Tone(0xF2F1EE, 0.12))
    /// The row the keyboard or a click picked.
    static let selected = color(
        Tone(0x21201E, 0.065), Tone(0xF2F1EE, 0.09), Tone(0x21201E, 0.16), Tone(0xF2F1EE, 0.18))
    /// A warmer, slightly stronger selection on glass than on paper.
    static let selectedPage = color(
        Tone(0x362616, 0.085), Tone(0xFFFFFF, 0.135), Tone(0x21201E, 0.16), Tone(0xF2F1EE, 0.18))
    /// A picker's sheet is glass with this much paper behind its rows, enough to read over
    /// any page while the window behind still shows through (`PaperSurface`).
    enum Glass {
        static let lightTint = 0.5
        static let darkTint = 0.6
    }
    /// A picker's solid sheet with Reduce Transparency or Increase Contrast: the page's
    /// paper, a step lighter in dark (`PaperSheet`).
    static let sheet = color(Tone(0xFBFAF8), Tone(0x2B2A28), Tone(0xFBFAF8), Tone(0x353431))
    /// The one shadow inside the window: a paper sheet floating over the page. None with
    /// Increase Contrast, where the solid edge does the work.
    enum Float {
        static let color = Look.color(Tone(0x21201E, 0.10), Tone(0x000000, 0.35))
        static let radius: CGFloat = 20
        static let y: CGFloat = 6
        /// Room in the sheet's window for the shadow.
        static let room: CGFloat = 28
    }
    /// The 36 pt sidebar mark. Its two shapes stay fixed for every expression.
    enum Companion {
        static let dot: CGFloat = 8
        static let gap: CGFloat = 3
        static let head = CGSize(width: 25, height: 18.5)
    }

    enum Voice {
        static let listening = CGSize(width: 72, height: 30)
        static let resting = CGSize(width: 27, height: 16)
    }
    /// The dark capsule, opaque: the pill's solid surface (Reduce Transparency, Increase
    /// Contrast); with some transparency, the pill's pre-26 fallback and the label under a mark.
    static let capsule = color(Tone(0x211F1B), Tone(0x211F1B))
    static let capsuleInk = Color.white
    /// The one forward action's fill, ink until Morse's color work; `onAccent` on it is 16:1 or more.
    static let accent = color(Tone(0x21201E), Tone(0xFFFFFF), Tone(0x0E0D0B), Tone(0xFFFFFF))
    static let onAccent = color(Tone(0xFFFFFF), Tone(0x21201E), Tone(0xFFFFFF), Tone(0x0E0D0B))
    static let accentText = accent
    /// Problem text and failed states. Always with words that say what's wrong.
    static let danger = color(Tone(0xB3261E), Tone(0xFF7B6E), Tone(0x8C1A14), Tone(0xFF9C92))
    /// A symbol that needs attention.
    static let warning = color(Tone(0x8A5A00), Tone(0xF0B54A), Tone(0x6B4600), Tone(0xF6C873))
    /// A passed check.
    static let success = color(Tone(0x27702F), Tone(0x6FCF83), Tone(0x1D5A24), Tone(0x93DFA3))
    /// A live microphone. Only the voice strokes and the recording control
    /// use this color, always with a change of shape.
    static let recording = color(Tone(0xC23727), Tone(0xFF866F), Tone(0x972416), Tone(0xFFAE98))

    /// The window's surface, under the sidebar and the page alike.
    static var surface: some View { paper }

    // MARK: Type. Allo follows the corresponding macOS text style.

    struct TypeStyle: Sendable {
        enum Face: Sendable {
            case standard(NSFont.Weight)
            case rounded(CGFloat)
        }

        let relativeTo: Font.TextStyle
        let size: CGFloat
        let face: Face

        init(_ relativeTo: Font.TextStyle, _ size: CGFloat, _ weight: NSFont.Weight = .regular) {
            self.relativeTo = relativeTo
            self.size = size
            face = .standard(weight)
        }

        init(_ relativeTo: Font.TextStyle, _ size: CGFloat, rounded weight: CGFloat) {
            self.relativeTo = relativeTo
            self.size = size
            face = .rounded(weight)
        }
    }

    static let wordmark = TypeStyle(.title, 21, rounded: 500)
    static let navigation = TypeStyle(.body, 14, rounded: 450)
    static let currentPage = TypeStyle(.body, 14, rounded: 530)
    static let hero = TypeStyle(.largeTitle, 26, rounded: 550)
    static let display = TypeStyle(.title, 22, rounded: 500)
    static let displayTracking: CGFloat = -0.45
    static let pageTitle = TypeStyle(.title2, 18, rounded: 520)
    static let compactTitle = TypeStyle(.title, 22, rounded: 550)
    static let weeklyTotal = TypeStyle(.title2, 20, rounded: 505)
    static let groupLabel = TypeStyle(.subheadline, bodySize, rounded: 530)
    static let section = TypeStyle(.title3, readingSize, rounded: 540)
    static let rowTitle = TypeStyle(.body, 14, rounded: 480)
    static let sectionLabel = TypeStyle(.subheadline, bodySize, rounded: 500)
    static let detailLabel = TypeStyle(.callout, 12, rounded: 450)
    private static let readingSize: CGFloat = 15
    static let reading = TypeStyle(.title3, readingSize)
    static let readingMedium = TypeStyle(.title3, readingSize, .medium)
    static let readingLeading: CGFloat = 3
    private static let bodySize: CGFloat = 13
    static let body = TypeStyle(.body, bodySize)
    static let bodyMedium = TypeStyle(.body, bodySize, .medium)
    static let bodyStrong = TypeStyle(.headline, bodySize, .semibold)
    static let label = TypeStyle(.callout, 12, .medium)
    static let callout = TypeStyle(.callout, 12)
    static let calloutBold = TypeStyle(.callout, 12, .bold)
    static let caption = TypeStyle(.caption, 10, .semibold)

    /// Insights is set in SF Mono like a printout (spec #251): Home's column on a 12 × 18 grid.
    enum Print {
        static let row: CGFloat = 18
        static let speed = Font.system(size: 48, weight: .semibold, design: .monospaced)
        static let number = Font.system(size: 24, weight: .medium, design: .monospaced)
        static let label = Font.system(size: 12, design: .monospaced)
        static let labelStrong = Font.system(size: 12, weight: .medium, design: .monospaced)
        /// The tape on half the text grid: a cell is half a character, a line half a row.
        enum Tape {
            static let cell: CGFloat = 3.6
            static let line: CGFloat = row / 2
            static let thickness: CGFloat = 3
            /// The companion after this week's line: 2 cells on, 5 cells wide, looking back.
            static let companionGap = 2
            static let companionCells = 5
            /// The menu bar's strip: this week's line in the popover, as the board draws it.
            static let stripCell: CGFloat = 3
            static let stripLine: CGFloat = 16
        }
        /// The Insights page: SF Mono 14 on a 14 × 20 grid, on the window's own background.
        enum Page {
            static let cell: CGFloat = 8.4
            static let row: CGFloat = 20
            static let text = Font.system(size: 14, design: .monospaced)
            static let strong = Font.system(size: 14, weight: .semibold, design: .monospaced)
            static let foot = Font.system(size: 13, design: .monospaced)
            /// "words a minute" at twice the cell, and the speed at 9 times it.
            static let subhead = Font.system(size: 28, weight: .medium, design: .monospaced)
            /// Before a speed, this week's words take its place at 6 times the text: 6 digits fit.
            static let heroSize: CGFloat = 126, heroWordsSize: CGFloat = 84
            static func hero(dark: Bool, size: CGFloat = heroSize) -> Font {
                Font(NSFont.monospacedSystemFont(ofSize: size, weight: NSFont.Weight(dark ? 0.27 : 0.3)))
            }
            /// From the hero's line box to the grid at `heroSize`: its glyphs sit a little left and high.
            static let heroNudge = CGSize(width: -4.4, height: -31)
            static let ink = Look.ink, quiet = Look.quiet
            static let thickness: CGFloat = 6
            static let companionCells = 3
            /// Margins: the window's text inset on the left, a little less on the right.
            static let leading: CGFloat = 40
            static let trailing: CGFloat = 32
            static let top: CGFloat = 26
            /// Columns, in cells: the key: value block, a tape line's total and its marks, the
            /// apps table, and the blank line the empty page draws.
            static let keys = 36
            static let key = 12
            static let value = 7
            static let total = 10
            static let totalWidth = 6
            static let tape = 19
            static let apps = 24
            /// An app's name gets 20 characters before it's shortened in the middle.
            static let appName = 20
            static let blankTape = 14
            /// A stacked key's text starts this many cells after its marks.
            static let legend = 13
            static let tip = Font.system(size: 11)
            /// Narrower than this many columns, the key: value block and the apps go below.
            static let roomy = 84
            /// From this many columns the page is a spread: this week on a left page `side`
            /// cells wide, a hairline `gutter` cells from each, and every week's tape on the right.
            static let spread = 120
            static let side = 46
            static let gutter = 3
            /// The printout's widest: the spread with the longest tape (7 dashes of 10 cells and
            /// the companion). A wider window leaves the room on the right, as other pages do.
            static let measure = 152
            /// The tooltip hangs under a mark, its right edge this far inside the mark's.
            static let tipInset: CGFloat = 7
        }
    }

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
    }

    /// Menu-like rows (sidebar button, popover, switcher) and rows with a subtitle.
    enum Row {
        static let inset: CGFloat = 10
        static let navigation: CGFloat = 40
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
    /// The native toolbar never changes height. Regular page titles sit beside the wordmark.
    static let titleRow: CGFloat = 52
    static let pageBand: CGFloat = 94
    static let detailBand: CGFloat = 68
    static let compactBand: CGFloat = 58
    static let formWidth: CGFloat = 600
    static let settingsHeight: CGFloat = 640
    static let shortcutWidth: CGFloat = 88
    static let shortcutEditorWidth: CGFloat = 304
    /// Where the app's name starts, clear of the window buttons.
    static let windowButtonsWidth: CGFloat = 88
    static let sidebarWidth: CGFloat = 200
    /// The weekly column on Dictation.
    static let panelWidth: CGFloat = 240
    static let headerHeight: CGFloat = 30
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
    #if DEBUG
        /// Snapshots set this to draw Increase Contrast values: macOS won't hand an app its
        /// high-contrast appearances unless the setting is on.
        nonisolated(unsafe) static var snapshotContrast = false
        /// The windows' snapshot looks: light, dark, and both with Increase Contrast.
        static let snapshotLooks = [
            ("", false, false), ("-dark", false, true), ("-contrast", true, false), ("-contrast-dark", true, true),
        ]

        /// Draws the app in a look for snapshots; `dark: nil` goes back to the system's.
        @MainActor static func snapshotLook(contrast: Bool, dark: Bool?) {
            snapshotContrast = contrast
            NSApp.appearance = dark.map { NSAppearance(named: $0 ? .darkAqua : .aqua) } ?? nil
        }
    #endif

    private static func color(_ light: Tone, _ dark: Tone, _ lightContrast: Tone? = nil, _ darkContrast: Tone? = nil)
        -> Color
    {
        Color(
            nsColor: NSColor(name: nil) { appearance in
                var match = appearance.bestMatch(from: [
                    .aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua,
                ])
                #if DEBUG
                    if snapshotContrast {
                        match = match == .darkAqua ? .accessibilityHighContrastDarkAqua : .accessibilityHighContrastAqua
                    }
                #endif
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

/// Font.custom cannot specify Allo's OpenType features. Scale the Core Text
/// font against the matching text style before passing it to SwiftUI.
struct ScaledType: DynamicProperty {
    @Environment(\.legibilityWeight) private var legibility
    @ScaledMetric private var size: CGFloat
    private let face: Look.TypeStyle.Face

    init(_ style: Look.TypeStyle) {
        face = style.face
        _size = ScaledMetric(wrappedValue: style.size, relativeTo: style.relativeTo)
    }

    func font(_ figures: MorseTypeface.Figures = .proportional) -> Font { Font(native(figures)) }

    func native(_ figures: MorseTypeface.Figures = .proportional) -> NSFont {
        switch face {
        case .standard(let weight):
            MorseTypeface.font(size: size, weight: legibility == .bold ? .bold : weight, figures: figures)
        case .rounded(let weight):
            MorseTypeface.font(size: size, roundedWeight: legibility == .bold ? 700 : weight, figures: figures)
        }
    }
}

private struct TypeModifier: ViewModifier {
    var type: ScaledType
    let tabular: Bool

    func body(content: Content) -> some View {
        content.font(type.font(tabular ? .tabular : .proportional))
    }
}

extension View {
    func font(_ style: Look.TypeStyle, tabular: Bool = false) -> some View {
        modifier(TypeModifier(type: ScaledType(style), tabular: tabular))
    }
}

/// Keep the original characters for selection and copying. Only the font
/// on a fraction changes, even when the same line also contains a date.
struct DictationText: View {
    private let text: String
    private var type: ScaledType

    init(_ text: String, style: Look.TypeStyle = Look.reading) {
        self.text = text
        type = ScaledType(style)
    }

    var body: some View {
        content.font(type.font())
    }

    private var content: Text {
        let ranges = MorseTypeface.fractionRanges(in: text)
        guard !ranges.isEmpty else { return Text(verbatim: text) }
        let fraction = type.font(.fraction)
        var styled = AttributedString(text)
        for range in ranges {
            if let span = Range(range, in: styled) { styled[span].font = fraction }
        }
        return Text(styled)
    }
}
