import MorseShell
import SwiftUI

/// The column's width, and the narrowest page that still shows it beside the history.
enum HomeColumn {
    static let width: CGFloat = Look.panelWidth - 2 * Look.Space.x20
    static let minPageWidth: CGFloat = 480

}

/// Dictation’s right column: how the habit is going, from the daily counts on this Mac, and
/// the way to the Insights page, which has the rest (apps this week among it).
struct HomeInsightColumn<Tip: View>: View {
    let insights: InsightsSummary?
    /// The daily counts the share card is made from.
    let totals: DailyTotals
    let openInsights: () -> Void
    /// At the column's foot, below the numbers.
    @ViewBuilder let tip: Tip

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Look.Space.x20) {
                if let insights {
                    numbers(insights)
                    HStack {
                        Button("Insights ›", action: openInsights)
                            .buttonStyle(.plain)
                            .font(Look.Print.labelStrong)
                            .frame(minHeight: Look.hitTarget)
                            .accessibilityLabel("Insights")
                            .help("Open Insights")
                        Spacer(minLength: Look.Space.x12)
                        InsightsShareButton(totals: totals)
                    }
                }
                if insights != nil {
                    Text("These numbers stay on this Mac. Clearing Morse history clears them.")
                        .font(Look.callout)
                        .lineSpacing(Look.Space.x2)
                        .foregroundStyle(Look.windowHint)
                        .fixedSize(horizontal: false, vertical: true)
                }
                tip.padding(.bottom, Look.Space.x24)
            }
            .frame(width: HomeColumn.width, alignment: .leading)
            // Inside the scroll area, so its bar rides the window's edge, not the numbers.
            .padding(.horizontal, Look.Space.x20)
        }
        .font(Look.body)
        .foregroundStyle(Look.ink)
        .frame(width: Look.panelWidth, alignment: .leading)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    @ViewBuilder private func numbers(_ insights: InsightsSummary) -> some View {
        if let speed = insights.wordsPerMinute {
            VStack(alignment: .leading, spacing: Look.Space.x4) {
                Text(speed, format: .number).font(Look.Print.speed).tracking(-0.5)
                Text("words a minute").font(Look.Print.labelStrong)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(speed) words a minute, measured from your speech this week")
        }
        number(insights.thisWeek, insights.weekLabel)
        // Before there's a speed, the week's words lead, and this says when it shows.
        if let untilSpeed = insights.untilSpeed {
            Text(untilSpeed)
                .font(Look.Print.label)
                .lineSpacing(Look.Space.x2)
                .foregroundStyle(Look.windowHint)
                .fixedSize(horizontal: false, vertical: true)
        }
        if insights.codeNames > 0 {
            number(insights.codeNames, insights.codeNames == 1 ? "code name spelled right" : "code names spelled right")
        }
        days(insights)
    }

    /// Every day since the first, as Morse tape.
    private func days(_ insights: InsightsSummary) -> some View {
        let since = insights.startedToday ? "Since today" : "Since \(insights.since.formatted(Self.sinceFormat))"
        let words = insights.totalWords == 1 ? "word" : "words"
        let days = insights.talkedDays == 1 ? "day" : "days"
        let total = "\(insights.totalWords.formatted()) \(words) on \(insights.talkedDays.formatted()) \(days)"
        return VStack(alignment: .leading, spacing: 0) {
            Text(since).font(Look.Print.labelStrong).frame(minHeight: Look.Print.row)
            InsightTape(tape: insights.tape).padding(.top, Look.Space.x4)
            if !insights.startedToday {
                Text(total).font(Look.Print.label).foregroundStyle(Look.windowHint)
                    .frame(minHeight: Look.Print.row).padding(.top, Look.Space.x8)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(insights.startedToday ? since : "\(since), \(total)")
    }

    /// "1 Sep" in any language: the tape's printout voice puts the day first (spec #251).
    private static var sinceFormat: Date.VerbatimFormatStyle {
        Date.VerbatimFormatStyle(
            format: "\(day: .defaultDigits) \(month: .abbreviated)", locale: .current, timeZone: .current,
            calendar: .current)
    }

    private func number(_ value: Int, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: Look.Space.x4) {
            Text(value, format: .number).font(Look.Print.number).lineLimit(1).minimumScaleFactor(0.6)
            Text(label).font(Look.Print.label).foregroundStyle(Look.windowHint).frame(minHeight: Look.Print.row)
        }
        .accessibilityElement(children: .combine)
    }
}
