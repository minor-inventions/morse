import MorseOverlay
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
        /// Exports use fixed sizes so the PNG is identical at every system text size.
        static let row: CGFloat = 30
        static let text = Font(MorseTypeface.font(size: 20, weight: .regular))
        static let strong = Font(MorseTypeface.font(size: 20, weight: .semibold, figures: .tabular))
        static let hero = Font(MorseTypeface.font(size: 180, roundedWeight: 550))
        static let heroWords = Font(MorseTypeface.font(size: 112, roundedWeight: 550))
        static let subhead = Font(MorseTypeface.font(size: 38, roundedWeight: 520))
        static let foot = Font(MorseTypeface.font(size: 18, weight: .regular))
        static let wordmark = Font(MorseTypeface.font(size: 22, roundedWeight: 500))
        /// Margins, and where the right column (since, the tape) starts.
        static let margin: CGFloat = 64
        static let top: CGFloat = 48
        static let right: CGFloat = 546
        static let heroTop: CGFloat = 88
        static let subheadTop: CGFloat = 300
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

        /// The sheet: two thumbnails at 1/8 with their names, the preview at 46%, its buttons.
        static let preview = CGSize(width: 552, height: 290)
        static let previewRadius: CGFloat = 8
        static let thumb = CGSize(width: 150, height: 79)
        static let thumbRadius: CGFloat = 6
        static let thumbGap: CGFloat = 28
        static let thumbLabelGap: CGFloat = 7
        /// The selected thumbnail's ring: a 2-point gap, then 3 points of accent.
        static let ringGap: CGFloat = 2
        static let ring: CGFloat = 3
        static let previewTop: CGFloat = 18
        static let sheetWidth: CGFloat = 600
        static let privacy = Look.callout
        static let thumbName = Look.callout
        static let thumbNameOn = Look.label

        static func fixed(_ hex: Int, _ alpha: CGFloat = 1) -> Color {
            Color(
                .sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
                blue: Double(hex & 0xFF) / 255, opacity: alpha)
        }
    }

    /// Paper shares the Terminal card's typography and geometry.
    enum Paper {
        static let ground = Card.fixed(0xFBFAF8)
        static let ink = Card.fixed(0x21201E)
        static let quiet = Card.fixed(0x6C6964)
        static let mark = Card.fixed(0x21201E)
        static let now = Card.fixed(0xD63F26)
        static let hairline = Card.fixed(0x21201E, 0.10)
        static let link = Font(MorseTypeface.font(size: 20, weight: .medium))
    }
}
