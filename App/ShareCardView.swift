import AppKit
import MorseCore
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
                Text("% ").foregroundStyle(Card.quiet) + Text(ShareCard.prompt)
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
            let words = printout.measured == nil
            Text(printout.hero)
                .font(words ? Card.heroWords : Card.hero)
                .monospacedDigit()
                .fixedSize()
                .offset(
                    x: words ? Card.heroWordsNudge : Card.heroNudge, y: words ? Card.heroWordsTop : Card.heroTop)
            Text(printout.heroLabel).font(Card.subhead).frame(height: 2 * Card.row).offset(y: Card.subheadTop)
            if let measured = printout.measured {
                Text(measured).foregroundStyle(Card.quiet).frame(height: Card.row).offset(y: Card.measuredTop)
            }
            VStack(alignment: .leading, spacing: 0) {
                ForEach(printout.facts, id: \.text) { fact in
                    (Text(fact.number) + Text(" ") + Text(fact.text).foregroundStyle(Card.quiet))
                        .frame(height: Card.row)
                }
            }
            .offset(y: printout.measured == nil ? Card.measuredTop : Card.factsTop)
        }
    }

    /// "Since 1 Sep  100,214 words on 74 days", then the tape since counting began.
    private var right: some View {
        let lines = card.tape.count
        let line = min(Card.tapeLine, Card.tapeHeight / CGFloat(max(lines, 1)))
        let scale = TapeScale(
            cell: Card.tapeCell, line: line, thickness: Card.tapeThickness * line / Card.tapeLine,
            companionGap: Look.Print.Tape.companionGap, companionCells: Look.Print.Tape.companionCells)
        return ZStack(alignment: .topLeading) {
            (Text(printout.since).foregroundStyle(Card.quiet) + Text("  ") + Text(printout.total)
                + Text(" ") + Text(printout.talked).foregroundStyle(Card.quiet))
                .frame(height: Card.row)
                .offset(y: Card.sinceTop)
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(card.tape.enumerated()), id: \.offset) { row, marks in
                    CardTapeLine(marks: marks, scale: scale, companion: row == lines - 1)
                }
            }
            .offset(y: Card.tapeTop)
        }
    }

    /// What Morse is and where to get it: every post points back.
    private var foot: some View {
        HStack(spacing: Card.footGap) {
            HStack(spacing: Card.gap) {
                TapeCompanion(
                    scale: TapeScale(
                        cell: Card.footMark / CGFloat(Look.Print.Tape.companionCells), line: Card.footHeight,
                        thickness: 0, companionGap: 0, companionCells: Look.Print.Tape.companionCells),
                    color: Card.ink)
                Text("Morse").font(Card.wordmark)
            }
            Text(ShareCard.tagline).foregroundStyle(Card.quiet)
            Spacer(minLength: 0)
            Text(ShareCard.link)
        }
        .font(Card.foot)
        .frame(width: Card.size.width - 2 * Card.margin, height: Card.footHeight)
        .padding(.horizontal, Card.margin)
    }
}

/// One line of the card's tape: dots and dashes in the card's mark color, today's in "now",
/// and the companion after this week's.
private struct CardTapeLine: View {
    let marks: [ShareCard.Mark]
    let scale: TapeScale
    let companion: Bool

    private typealias Card = Look.Print.Card

    var body: some View {
        let cells = marks.last.map { $0.start + $0.cells } ?? 0
        let inset = (scale.cell - scale.thickness) / 2
        ZStack(alignment: .topLeading) {
            ForEach(marks, id: \.start) { mark in
                Capsule()
                    .fill(mark.isToday ? Card.now : Card.mark)
                    .frame(width: CGFloat(mark.cells) * scale.cell - 2 * inset, height: scale.thickness)
                    .offset(x: CGFloat(mark.start) * scale.cell + inset, y: (scale.line - scale.thickness) / 2)
            }
            if companion {
                TapeCompanion(scale: scale, color: Card.mark)
                    .offset(x: scale.companionStart(after: cells), y: (scale.line - TapeCompanion.height(scale)) / 2)
            }
        }
        .frame(height: scale.line, alignment: .topLeading)
    }
}

/// The card as a PNG: drawn offscreen at 2x, never shown to anything but the user's clipboard
/// or the file they pick.
enum ShareImage {
    @MainActor static func png(_ card: ShareCard, calendar: Calendar = .current) -> Data? {
        let view = ShareCardView(card: card, printout: card.printout(calendar: calendar))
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
