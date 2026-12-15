import MorseCore
import SwiftUI

/// Home's right column: the last 7 days, from the history on this Mac.
struct HomeWeek: View {
    let summary: WeekSummary

    /// The column's width, and the narrowest page that still shows it beside the history.
    static let width: CGFloat = 188
    static let minPageWidth: CGFloat = 660

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Last 7 days")
                .font(.callout.weight(.semibold))
                .foregroundStyle(Look.quiet)
                .accessibilityAddTraits(.isHeader)
            number(summary.words, "words said")
            number(summary.dictations, summary.today > 0 ? "dictations, \(summary.today) today" : "dictations")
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
        .font(.body)
        .foregroundStyle(Look.ink)
        .frame(width: Self.width, alignment: .leading)
    }

    private func number(_ value: Int, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(value, format: .number)
                .font(.system(size: 26, weight: .semibold))
                .tracking(-0.4)
                .monospacedDigit()
            Text(label).foregroundStyle(Look.quiet)
        }
        .accessibilityElement(children: .combine)
    }
}
