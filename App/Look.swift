import AppKit
import SwiftUI

/// Morse's own look inside its window (decision record 7): warm paper, warm ink, one
/// ink-blue accent. Named once here, light and dark; views never use raw values.
/// The window, sidebar, buttons and menus stay the Mac's own.
enum Look {
    /// Window background.
    static let paper = color(light: 0xFBF9F4, dark: 0x1C1B19)
    /// Sidebar, and the selected row.
    static let paper2 = color(light: 0xF3EFE6, dark: 0x2A2823)
    /// Text.
    static let ink = color(light: 0x23211D, dark: 0xECE8DF)
    /// Secondary text: 5.6:1 on paper in light, 6.3:1 in dark.
    static let quiet = color(light: 0x6B655A, dark: 0xA29C8F)
    /// The one action that moves you forward on a screen. Nothing else.
    static let accent = color(light: 0x2D4A8A, dark: 0x4A65A3)
    /// Hairline edges: the try-it page.
    static let rule = Color(
        nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
                ? NSColor(srgbRed: 236 / 255, green: 232 / 255, blue: 223 / 255, alpha: 0.14)
                : NSColor(srgbRed: 35 / 255, green: 33 / 255, blue: 29 / 255, alpha: 0.12)
        })

    /// The one heading per screen. Everything else is the Mac's own font, so Bold
    /// Text and larger text sizes keep working.
    static let display = Font.system(size: 44, weight: .regular, design: .serif)
    /// Slightly tight: -0.015em at 44 pt.
    static let displayTracking: CGFloat = -0.66
    /// What the user said.
    static let reading = Font.system(size: 15)
    /// Line height 1.5 at 15 pt: the extra space between lines.
    static let readingLeading: CGFloat = 4

    /// Space between rows, clearly larger than within a row.
    static let rowGap: CGFloat = 12
    /// A settings form's extra side margin, so its groups line up with the heading's 48.
    static let formInset: CGFloat = 28
    /// The page top, above the heading.
    static let pageTop: CGFloat = 96

    private static func color(light: Int, dark: Int) -> Color {
        Color(
            nsColor: NSColor(name: nil) { appearance in
                let hex = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
                return NSColor(
                    srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
                    blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
            })
    }
}
