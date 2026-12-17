import SwiftUI

/// The share card's look (spec #251, board P7) and the sheet around it (P6). The card is
/// always the terminal, whatever the Mac's appearance, so its colors are fixed: a dark ground,
/// ink, quiet and tape, and "now" for today. The Insights page itself uses the window's background.
extension Look.Print {
    enum Card {
        /// 1200 × 630 points, drawn at 2x: a 2400 × 1260 PNG.
        static let size = CGSize(width: 1200, height: 630)
        static let scale: CGFloat = 2
        static let ground = fixed(0x161513)
        static let ink = fixed(0xEBE8E2)
        static let quiet = fixed(0x9A968E)
        static let mark = fixed(0xD6D2CA)
        static let now = fixed(0xFF5A3D)
        static let hairline = fixed(0xEBE8E2, 0.16)
        /// SF Mono 20 on a 30-point row; nothing on the card is under 16.
        static let text = Font.system(size: 20, design: .monospaced)
        static let row: CGFloat = 30
        static let hero = Font(NSFont.monospacedSystemFont(ofSize: 200, weight: NSFont.Weight(0.27)))
        /// This week's words in the speed's place: 6 digits fit left of the tape at 120.
        static let heroWords = Font(NSFont.monospacedSystemFont(ofSize: 120, weight: NSFont.Weight(0.27)))
        static let subhead = Font.system(size: 40, weight: .medium, design: .monospaced)
        static let foot = Font.system(size: 18, design: .monospaced)
        /// The footer's wordmark is the app's UI face, not the printout's.
        static let wordmark = Font.system(size: 22, weight: .semibold)
        /// Margins, and where the right column (since, the tape) starts.
        static let margin: CGFloat = 64
        static let top: CGFloat = 48
        static let right: CGFloat = 546
        /// The hero's glyphs, from the text grid: where their box starts.
        static let heroTop: CGFloat = 82
        static let heroNudge: CGFloat = -7
        /// The smaller words hero sits on the same baseline.
        static let heroWordsTop: CGFloat = 146
        static let heroWordsNudge: CGFloat = -4
        static let subheadTop: CGFloat = 291
        static let measuredTop: CGFloat = 366
        static let factsTop: CGFloat = 426
        static let sinceTop: CGFloat = 126
        /// The tape: 10-point cells, a 20-point line with an 8-point mark, from here down to
        /// the hairline; past 18 lines the lines close up.
        static let tapeTop: CGFloat = 164
        static let tapeHeight: CGFloat = 360
        static let tapeCell: CGFloat = 10
        static let tapeLine: CGFloat = 20
        static let tapeThickness: CGFloat = 8
        static let hairlineTop: CGFloat = 544
        static let footTop: CGFloat = 568
        static let footHeight: CGFloat = 40
        static let footGap: CGFloat = 24
        static let footMark: CGFloat = 39
        static let gap: CGFloat = 12

        /// The sheet: the preview at 46%, and its buttons.
        static let preview = CGSize(width: 552, height: 290)
        static let previewRadius: CGFloat = 8
        static let sheetWidth: CGFloat = 600
        static let privacy = Font.system(size: 12)

        private static func fixed(_ hex: Int, _ alpha: CGFloat = 1) -> Color {
            Color(
                .sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
                blue: Double(hex & 0xFF) / 255, opacity: alpha)
        }
    }
}
