import MorseCore
import SwiftUI

/// The column's width, and the narrowest page that still shows it beside the history.
enum HomeColumn {
    static let width: CGFloat = Look.panelWidth - 2 * Look.Space.x20
    static let minPageWidth: CGFloat = 480
}

/// Dictation’s right column: the last 7 days, from the history on this Mac.
struct HomeWeek<Tip: View>: View {
    let summary: WeekSummary?
    /// At the column's foot, below the numbers.
    @ViewBuilder let tip: Tip

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Look.Space.x16) {
                if let summary { numbers(summary) }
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

    @ViewBuilder private func numbers(_ summary: WeekSummary) -> some View {
        Text("Last 7 days")
            .font(Look.sectionLabel)
            .foregroundStyle(Look.windowHint)
            .accessibilityAddTraits(.isHeader)
        number(summary.words, summary.words == 1 ? "word said" : "words said")
        let noun = summary.dictations == 1 ? "dictation" : "dictations"
        number(summary.dictations, summary.today > 0 ? "\(noun), \(summary.today) today" : noun)
        if !summary.apps.isEmpty {
            VStack(alignment: .leading, spacing: Look.Space.x8) {
                Text("Top apps").font(Look.sectionLabel).foregroundStyle(Look.windowHint)
                    .accessibilityAddTraits(.isHeader)
                Grid(alignment: .leading, horizontalSpacing: Look.Space.x8, verticalSpacing: Look.Space.x6) {
                    ForEach(summary.apps, id: \.name) { app in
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

    private func number(_ value: Int, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: Look.Space.x2) {
            Text(value, format: .number)
                .font(Look.weeklyTotal, tabular: true)
                .tracking(Look.displayTracking)
            Text(label).font(Look.callout, tabular: true).foregroundStyle(Look.windowHint)
        }
        .accessibilityElement(children: .combine)
    }
}
