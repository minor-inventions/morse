import AppKit
import MorseShell
import SwiftUI

/// The Terminal card (spec #251, board P7), 1200 × 630 points. `ShareCard` holds only numbers,
/// dates and marks and prints every word; this lays them out. Always the terminal, whatever
/// the Mac's appearance.
struct ShareCardView: View {
    let card: ShareCard
    let printout: ShareCard.Printout

    private typealias Card = Look.Print.Card

    var body: some View {
        ZStack(alignment: .topLeading) {
            Card.ground
            HStack(spacing: 0) {
                Text(printout.title).font(Card.strong)
                Spacer()
                Text(printout.range).foregroundStyle(Card.quiet)
            }
            .frame(height: Card.row)
            .padding(.horizontal, Card.margin)
            .offset(y: Card.top)
            left.offset(x: Card.margin)
            right.offset(x: Card.right)
            Card.hairline
                .frame(width: Card.size.width - 2 * Card.margin, height: 1)
                .offset(x: Card.margin, y: Card.hairlineTop)
            foot.offset(y: Card.footTop)
        }
        .font(Card.text)
        .foregroundStyle(Card.ink)
        .frame(width: Card.size.width, height: Card.size.height, alignment: .topLeading)
        .environment(\.colorScheme, .dark)
    }

    /// The speed (or the week's words) and the facts under it.
    private var left: some View {
        ZStack(alignment: .topLeading) {
            CardHeadline(printout: printout)
            if let measured = printout.measured {
                Text(measured).foregroundStyle(Card.quiet).frame(height: Card.row).offset(y: Card.measuredTop)
            }
            VStack(alignment: .leading, spacing: 0) {
                ForEach(printout.facts, id: \.text) { fact in
                    (Text(fact.number).font(Card.strong) + Text(" ") + Text(fact.text).foregroundStyle(Card.quiet))
                        .frame(height: Card.row)
                }
            }
            .offset(y: printout.measured == nil ? Card.measuredTop : Card.factsTop)
        }
    }

    /// "Since 1 Sep  100,214 words on 74 days", then the tape since counting began.
    private var right: some View {
        ZStack(alignment: .topLeading) {
            (Text(printout.since).foregroundStyle(Card.quiet) + Text("  ") + Text(printout.total)
                + Text(" ") + Text(printout.talked).foregroundStyle(Card.quiet))
                .frame(height: Card.row)
                .offset(y: Card.sinceTop)
            CardTape(tape: card.tape, mark: Card.mark, now: Card.now).offset(y: Card.tapeTop)
        }
    }

    private var foot: some View {
        CardFoot(ink: Card.ink, quiet: Card.quiet, font: Card.foot, wordmark: Card.wordmark, link: Card.foot)
    }
}

/// Both cards' foot: what Morse is and where to get it, so every post points back.
struct CardFoot: View {
    let ink: Color
    let quiet: Color
    let font: Font
    let wordmark: Font
    let link: Font

    private typealias Card = Look.Print.Card

    var body: some View {
        HStack(spacing: Card.footGap) {
            HStack(spacing: Card.gap) {
                TapeCompanion(
                    scale: TapeScale(
                        cell: Card.footMark / CGFloat(Look.Print.Tape.companionCells), line: Card.footHeight,
                        thickness: 0, companionGap: 0, companionCells: Look.Print.Tape.companionCells),
                    color: ink)
                Text("Morse").font(wordmark)
            }
            Text(ShareCard.tagline).foregroundStyle(quiet)
            Spacer(minLength: 0)
            Text(ShareCard.link).font(link)
        }
        .font(font)
        .foregroundStyle(ink)
        .frame(width: Card.size.width - 2 * Card.margin, height: Card.footHeight)
        .padding(.horizontal, Card.margin)
    }
}

/// Both cards' tape, from the same marks as the page: one line a week down to the hairline,
/// closing up past 18 lines. No strips behind the lines.
struct CardTape: View {
    let tape: [[ShareCard.Mark]]
    let mark: Color
    let now: Color

    private typealias Card = Look.Print.Card

    var body: some View {
        let lines = tape.count
        let line = min(Card.tapeLine, Card.tapeHeight / CGFloat(max(lines, 1)))
        let scale = TapeScale(
            cell: Card.tapeCell, line: line, thickness: Card.tapeThickness * line / Card.tapeLine,
            companionGap: Look.Print.Tape.companionGap, companionCells: Look.Print.Tape.companionCells)
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(tape.enumerated()), id: \.offset) { row, marks in
                CardTapeLine(marks: marks, scale: scale, companion: row == lines - 1, mark: mark, now: now)
            }
        }
    }
}

/// One line of the card's tape: dots and dashes in the card's mark color, today's in "now",
/// and the companion after this week's.
private struct CardTapeLine: View {
    let marks: [ShareCard.Mark]
    let scale: TapeScale
    let companion: Bool
    let mark: Color
    let now: Color

    var body: some View {
        let cells = marks.last.map { $0.start + $0.cells } ?? 0
        let inset = (scale.cell - scale.thickness) / 2
        ZStack(alignment: .topLeading) {
            ForEach(marks, id: \.start) { day in
                Capsule()
                    .fill(day.isToday ? now : mark)
                    .frame(width: CGFloat(day.cells) * scale.cell - 2 * inset, height: scale.thickness)
                    .offset(x: CGFloat(day.start) * scale.cell + inset, y: (scale.line - scale.thickness) / 2)
            }
            if companion {
                TapeCompanion(scale: scale, color: mark)
                    .offset(x: scale.companionStart(after: cells), y: (scale.line - TapeCompanion.height(scale)) / 2)
            }
        }
        .frame(height: scale.line, alignment: .topLeading)
    }
}

/// The card as a PNG: drawn offscreen at 2x, and handed only to what the user picks: the
/// clipboard, a file, or a share target from the Mac's menu.
enum ShareImage {
    @MainActor static func png(
        _ card: ShareCard, style: ShareCard.Style = .terminal, calendar: Calendar = .current
    ) -> Data? {
        let printout = card.printout(style, calendar: calendar)
        let view = Group {
            switch style {
            case .terminal: ShareCardView(card: card, printout: printout)
            case .paper: PaperCardView(card: card, printout: printout)
            }
        }
        let renderer = ImageRenderer(content: view)
        renderer.scale = Look.Print.Card.scale
        renderer.isOpaque = true
        guard let image = renderer.cgImage else { return nil }
        let bitmap = NSBitmapImageRep(cgImage: image)
        // 1200 × 630 points: apps that read the size paste it at that size, crisp.
        bitmap.size = Look.Print.Card.size
        return bitmap.representation(using: .png, properties: [:])
    }
}

/// Keep long weekly totals inside the left column and align both card styles.
struct CardHeadline: View {
    let printout: ShareCard.Printout
    private typealias Card = Look.Print.Card

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(printout.hero)
                .font(printout.measured == nil ? Card.heroWords : Card.hero)
                .tracking(-3)
                .lineLimit(1)
                .minimumScaleFactor(0.3)
                .frame(height: Card.subheadTop - Card.heroTop, alignment: .bottomLeading)
            Text(printout.heroLabel).font(Card.subhead)
        }
        .frame(width: Card.right - Card.margin - Card.footGap, alignment: .leading)
        .offset(y: Card.heroTop)
    }
}
