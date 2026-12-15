import MorseCore
import SwiftUI

/// The column's width, and the narrowest page that still shows it beside the history.
enum HomeColumn {
    static let width: CGFloat = Look.panelWidth - 2 * Look.Space.x20
    static let minPageWidth: CGFloat = 480
}

/// Home's right column: the last 7 days, from the history on this Mac.
struct HomeWeek<Tip: View>: View {
    let summary: WeekSummary?
    /// At the column's foot, below the numbers.
    @ViewBuilder let tip: Tip

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Look.Space.x16) {
                if let summary { numbers(summary) }
                tip.padding(.bottom, Look.Space.x24)
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(Look.body)
        .foregroundStyle(Look.ink)
        .frame(width: HomeColumn.width, alignment: .leading)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    @ViewBuilder private func numbers(_ summary: WeekSummary) -> some View {
        Text("Last 7 days")
            .font(Look.label)
            .foregroundStyle(Look.quiet)
            .accessibilityAddTraits(.isHeader)
        number(summary.words, summary.words == 1 ? "word said" : "words said")
        let noun = summary.dictations == 1 ? "dictation" : "dictations"
        number(summary.dictations, summary.today > 0 ? "\(noun), \(summary.today) today" : noun)
        if !summary.apps.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text("Mostly into").foregroundStyle(Look.quiet)
                Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 5) {
                    ForEach(summary.apps, id: \.name) { app in
                        GridRow {
                            Text(app.name).lineLimit(1).truncationMode(.middle)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Text(app.count, format: .number).monospacedDigit().foregroundStyle(Look.quiet)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
    }

    private func number(_ value: Int, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(value, format: .number)
                .font(Look.display)
                .tracking(Look.displayTracking)
                .monospacedDigit()
            Text(label).foregroundStyle(Look.quiet)
        }
        .accessibilityElement(children: .combine)
    }
}
