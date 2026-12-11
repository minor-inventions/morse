import AppKit
import SwiftUI

/// Native chrome and controls, warm paper and ink inside the window (ADRs 0007 and 0011).
enum Look {
    static let paper = color(light: 0xFBF9F4, dark: 0x1C1B19)
    static let paper2 = color(light: 0xF1EDE4, dark: 0x302E29)
    static let ink = color(light: 0x23211D, dark: 0xF1EDE4)
    static let quiet = color(light: 0x686156, dark: 0xB4ACA0, stronger: (0x463F36, 0xDED9D0))
    static let rule = ink.opacity(0.16)
    static let hover = ink.opacity(0.06)
    /// Only the action that moves you forward.
    static let accent = color(light: 0x2D4A8A, dark: 0x4A65A3)

    /// New York for a single page title. Everything the user reads or edits is SF.
    static let display = Font.system(size: 30, weight: .regular, design: .serif)
    static let displayTracking: CGFloat = -0.45
    static let reading = Font.title3
    static let readingLeading: CGFloat = 3
    static let section = Font.title3.weight(.semibold)

    static let pageInset: CGFloat = 32
    static let pageTop: CGFloat = 20
    static let pageWidth: CGFloat = 680
    static let formMargin: CGFloat = 20
    static let setupWidth: CGFloat = 960

    private static func color(light: Int, dark: Int, stronger: (Int, Int)? = nil) -> Color {
        Color(
            nsColor: NSColor(name: nil) { appearance in
                let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
                let contrast =
                    appearance.name == .accessibilityHighContrastAqua
                    || appearance.name == .accessibilityHighContrastDarkAqua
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
            .font(Look.display)
            .tracking(Look.displayTracking)
            .foregroundStyle(Look.ink)
            .accessibilityAddTraits(.isHeader)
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
    @Environment(\.pixelLength) private var pixel
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 10)
        content
            .background(Look.paper2, in: shape)
            .overlay {
                shape.strokeBorder(
                    focused
                        ? Color(nsColor: .keyboardFocusIndicatorColor)
                        : contrast == .increased ? Look.quiet : Look.rule,
                    lineWidth: focused ? 2 : pixel
                )
                .allowsHitTesting(false)
            }
    }
}
