import MorseCore
import SwiftUI

/// Home's right column: the last 7 days, from the history on this Mac.
struct HomeWeek: View {
    let summary: WeekSummary?
    var tryThis: HomeTip?
    let askKey: String?

    /// The column's width, and the narrowest page that still shows it beside the history.
    static let width: CGFloat = 188
    static let minPageWidth: CGFloat = 660

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            if let summary { numbers(summary) }
            if tryThis == .askScreen, let askKey {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Try this")
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(Look.quiet)
                        .padding(.bottom, 2)
                        .accessibilityAddTraits(.isHeader)
                    Text("Ask about your screen").fontWeight(.semibold)
                    Text(
                        "\(askKey) and ask “what does this error mean?” Morse answers out loud and points at the line."
                    )
                    .foregroundStyle(Look.quiet)
                    .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.top, summary == nil ? 0 : 16)
                .overlay(alignment: .top) { if summary != nil { Hairline() } }
            }
        }
        .font(.body)
        .foregroundStyle(Look.ink)
        .frame(width: Self.width, alignment: .leading)
    }

    @ViewBuilder private func numbers(_ summary: WeekSummary) -> some View {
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
