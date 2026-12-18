import MorseShell
import SwiftUI

/// The Paper card (spec #251, board P8), 1200 × 630 points: the Terminal card's numbers and
/// tape printed on paper, with the speed in SF Pro Rounded. `ShareCard` prints every word;
/// this lays them out. Always paper, whatever the Mac's appearance.
struct PaperCardView: View {
    let card: ShareCard
    let printout: ShareCard.Printout

    private typealias Card = Look.Print.Card
    private typealias Paper = Look.Print.Paper

    var body: some View {
        ZStack(alignment: .topLeading) {
            Paper.ground
            HStack(spacing: 0) {
                Text(printout.title)
                Spacer()
                Text(printout.range)
            }
            .foregroundStyle(Paper.quiet)
            .frame(height: Card.row)
            .padding(.horizontal, Card.margin)
            .offset(y: Card.top)
            left.offset(x: Card.margin)
            right.offset(x: Card.right)
            Paper.hairline
                .frame(width: Card.size.width - 2 * Card.margin, height: 1)
                .offset(x: Card.margin, y: Card.hairlineTop)
            CardFoot(ink: Paper.ink, quiet: Paper.quiet, font: Paper.text, wordmark: Card.wordmark, link: Paper.link)
                .offset(y: Card.footTop)
        }
        .font(Paper.text)
        .foregroundStyle(Paper.ink)
        .frame(width: Card.size.width, height: Card.size.height, alignment: .topLeading)
        .environment(\.colorScheme, .light)
    }

    /// The speed (or the week's words), how long it was measured over, and the facts.
    private var left: some View {
        ZStack(alignment: .topLeading) {
            let words = printout.measured == nil
            Text(printout.hero)
                .font(words ? Paper.heroWords : Paper.hero)
                .tracking(words ? Paper.heroWordsTracking : Paper.heroTracking)
                .monospacedDigit()
                .fixedSize()
                .offset(
                    x: words ? Paper.heroWordsNudge : Paper.heroNudge, y: words ? Paper.heroWordsTop : Paper.heroTop)
            Text(printout.heroLabel)
                .font(Paper.subhead)
                .tracking(Paper.subheadTracking)
                .frame(height: Paper.subheadHeight)
                .offset(y: Paper.subheadTop)
            if let measured = printout.measured {
                Text(measured).foregroundStyle(Paper.quiet).frame(height: Card.row).offset(y: Paper.measuredTop)
            }
            VStack(alignment: .leading, spacing: 0) {
                ForEach(printout.facts, id: \.text) { fact in
                    (Text(fact.number).font(Paper.strong) + Text(" ") + Text(fact.text).foregroundStyle(Paper.quiet))
                        .frame(height: Card.row)
                }
            }
            .offset(y: printout.measured == nil ? Paper.measuredTop : Card.factsTop)
        }
    }

    /// "100,214 words since 1 September, on 74 days", then the same tape as the page's.
    private var right: some View {
        ZStack(alignment: .topLeading) {
            (Text(printout.total).font(Paper.strong) + Text(" ")
                + Text("\(printout.since) \(printout.talked)").foregroundStyle(Paper.quiet))
                .frame(height: Card.row)
                .offset(y: Card.sinceTop)
            CardTape(tape: card.tape, mark: Paper.mark, now: Paper.now).offset(y: Card.tapeTop)
        }
    }
}
