import MorseCore
import SwiftUI

/// The column's width, and the narrowest page that still shows it beside the history.
enum HomeColumn {
    static let width: CGFloat = Look.panelWidth - 2 * Look.Space.x20
    static let minPageWidth: CGFloat = 480

}

/// Dictation’s right column: how the habit is going, from the daily counts on this Mac,
/// then the apps talked into most this week, from history.
struct HomeInsightColumn<Tip: View>: View {
    let insights: InsightsSummary?
    let week: WeekSummary?
    /// At the column's foot, below the numbers.
    @ViewBuilder let tip: Tip

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Look.Print.row) {
                if let insights { numbers(insights) }
                if let week, !week.apps.isEmpty { apps(week) }
                if insights != nil {
                    Text("These numbers stay on this Mac. Clearing Morse history clears them.")
                        .font(Look.Print.label)
                        .lineSpacing(Look.Print.row - 15)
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
        } else {
            Text("Words a minute shows after 2 minutes of talking.")
                .font(Look.Print.label)
                .lineSpacing(Look.Print.row - 15)
                .foregroundStyle(Look.windowHint)
                .fixedSize(horizontal: false, vertical: true)
        }
        number(insights.thisWeek, insights.weekLabel)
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
            Text(since).font(Look.Print.labelStrong).frame(height: Look.Print.row)
            InsightTape(tape: insights.tape)
            if !insights.startedToday {
                Text(total).font(Look.Print.label).foregroundStyle(Look.windowHint)
                    .frame(height: Look.Print.row).padding(.top, Look.Print.row)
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
        VStack(alignment: .leading, spacing: 0) {
            Text(value, format: .number).font(Look.Print.number).frame(height: 2 * Look.Print.row)
            Text(label).font(Look.Print.label).foregroundStyle(Look.windowHint).frame(minHeight: Look.Print.row)
        }
        .accessibilityElement(children: .combine)
    }

    private func apps(_ week: WeekSummary) -> some View {
        VStack(alignment: .leading, spacing: Look.Space.x8) {
            Text("Top apps").font(Look.sectionLabel).foregroundStyle(Look.windowHint)
                .accessibilityAddTraits(.isHeader)
            Grid(alignment: .leading, horizontalSpacing: Look.Space.x8, verticalSpacing: Look.Space.x6) {
                ForEach(week.apps, id: \.name) { app in
                    GridRow {
                        Text(app.name).lineLimit(1).truncationMode(.middle)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(app.count, format: .number)
                            .font(Look.callout, tabular: true)
                            .foregroundStyle(Look.windowHint)
                            .gridColumnAlignment(.trailing)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}
