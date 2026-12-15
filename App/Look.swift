import AppKit
import SwiftUI

/// Native chrome and controls, warm paper and ink inside the window (ADRs 0007 and 0011).
enum Look {
    static let paper = color(light: 0xFBF9F4, dark: 0x1C1B19)
    static let paper2 = color(light: 0xF1EDE4, dark: 0x302E29)
    static let ink = color(light: 0x23211D, dark: 0xF1EDE4)
    static let quiet = color(light: 0x686156, dark: 0xB4ACA0, stronger: (0x463F36, 0xDED9D0))
    static var surface: some View {
        Color(nsColor: .textBackgroundColor).overlay(paper.opacity(0.4))
    }

    static let rule = ink.opacity(0.16)
    static let hover = ink.opacity(0.06)
    static let capsule = Color(red: 0.13, green: 0.12, blue: 0.105, opacity: 0.94)
    /// Only the action that moves you forward.
    static let accent = color(light: 0x2D4A8A, dark: 0x4A65A3)

    /// The sidebar app name and page headings use the system interface face.
    static let display = Font.title.weight(.semibold)
    static let pageTitle = Font.title2.weight(.semibold)
    static let displayTracking: CGFloat = -0.45
    static let reading = Font.title3
    static let readingLeading: CGFloat = 3
    static let section = Font.title3.weight(.semibold)
    /// Home's top line: how to talk to Morse.
    static let homeLine = Font.system(size: 24, weight: .semibold)

    static let pageInset: CGFloat = 32
    static let pageTop: CGFloat = 20
    /// Setup scrolls independently below the Mac's standard window buttons.
    static let windowControlsInset: CGFloat = 36
    /// The sidebar label, detail heading and search share one line below the buttons.
    static let headerTop: CGFloat = 32
    static let headerHeight: CGFloat = 30
    /// Pages with toolbar controls start below them.
    static let toolbarClearance: CGFloat = 60
    /// The sidebar title sits lower than page headings, clear of the window buttons.
    static let sidebarTitleTop: CGFloat = 36
    /// The same, where the window's toolbar makes the sidebar run up to the window's top.
    static let toolbarSidebarTitleTop: CGFloat = 56
    static let sidebarTitleBottom: CGFloat = 20
    static let pageWidth: CGFloat = 680
    static let formMargin: CGFloat = 20
    static let setupWidth: CGFloat = 960

    /// A narrow detail column needs the full space inside the native form margins.
    static func inset(for width: CGFloat) -> CGFloat {
        width < 400 ? formMargin : pageInset
    }

    private static func color(light: Int, dark: Int, stronger: (Int, Int)? = nil) -> Color {
        Color(
            nsColor: NSColor(name: nil) { appearance in
                let match = appearance.bestMatch(from: [
                    .aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua,
                ])
                let isDark = match == .darkAqua || match == .accessibilityHighContrastDarkAqua
                let contrast = match == .accessibilityHighContrastAqua || match == .accessibilityHighContrastDarkAqua
                let values = contrast ? stronger ?? (light, dark) : (light, dark)
                let hex = isDark ? values.1 : values.0
                return NSColor(
                    srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
                    blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
            })
    }
}

struct PageTitle: View {
    let title: String

    var body: some View {
        Text(title)
            .font(Look.pageTitle)
            .lineLimit(1)
            .truncationMode(.middle)
            .foregroundStyle(Look.ink)
            .frame(minHeight: Look.headerHeight)
            .accessibilityAddTraits(.isHeader)
    }
}

/// The name at the top of a sidebar: a title, with room above and below it.
struct SidebarTitle: View {
    var title = "Morse"
    var showsMark = true

    var body: some View {
        HStack(spacing: 9) {
            if showsMark {
                Mark.idle.view(height: 17).accessibilityHidden(true)
            }
            Text(title).font(.system(size: 20, weight: .semibold)).tracking(-0.3)
        }
        .foregroundStyle(Look.ink)
        .frame(minHeight: Look.headerHeight)
        .accessibilityAddTraits(.isHeader)
    }
}

extension View {
    /// AppKit dims even a tinted placeholder. Keep the field's label and draw its hint at full contrast.
    func fieldPrompt(
        _ prompt: LocalizedStringKey, compact: LocalizedStringKey? = nil, label: LocalizedStringKey? = nil,
        when empty: Bool
    ) -> some View {
        // A stable, full label even when the hint shrinks or disappears as the user types.
        accessibilityLabel(Text(label ?? prompt))
            .overlay(alignment: .leading) {
                if empty {
                    ViewThatFits(in: .horizontal) {
                        Text(prompt)
                        if let compact { Text(compact) }
                    }
                    .lineLimit(1)
                    .foregroundStyle(Look.quiet)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
            }
    }

    /// Native form footers default to trailing alignment on the Mac.
    func settingsNote() -> some View {
        font(.callout)
            .lineSpacing(2)
            .foregroundStyle(Look.quiet)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct Hairline: View {
    @Environment(\.pixelLength) private var pixel
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        Rectangle()
            .fill(contrast == .increased ? Look.quiet : Look.rule)
            .frame(height: pixel)
            .accessibilityHidden(true)
    }
}

/// A single outline around an editable surface, including its leading and trailing controls.
struct EditingSurface: ViewModifier {
    let focused: Bool
    var compact = false
    @Environment(\.pixelLength) private var pixel
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: compact ? 7 : 10)
        content
            .background(compact ? Look.hover : Look.paper2, in: shape)
            .overlay {
                shape.strokeBorder(
                    focused
                        ? Color(nsColor: .keyboardFocusIndicatorColor)
                        : contrast == .increased ? Look.quiet : compact ? .clear : Look.rule,
                    lineWidth: focused ? 2 : pixel
                )
                .allowsHitTesting(false)
            }
    }
}
