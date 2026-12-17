import MorseCore
import SwiftUI

/// The popover's glance at the habit (spec #251, board frame H5): this week's tape and
/// "152 words a minute". Like a menu item, it opens Morse on click. Nothing in it moves:
/// the popover opens many times a day.
struct PopoverInsightRow: View {
    let insights: InsightsSummary
    let open: () -> Void
    @State private var hovering = false

    /// Where a click goes. Home until the Insights page lands (#255).
    static let page: MainView.Page = .home

    var body: some View {
        let glance = insights.glance()
        Button(action: open) {
            HStack(spacing: Look.Space.x12) {
                TapeLine(
                    marks: insights.tape.lines.last ?? [], cell: Look.Print.Tape.stripCell,
                    height: Look.Print.Tape.stripLine
                )
                .accessibilityHidden(true)
                Text(glance).foregroundStyle(Look.ink).lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, Look.Row.inset)
            .frame(height: Look.Row.compact)
            .background(hovering ? Look.hover : .clear, in: .rect(cornerRadius: Look.Radius.sm))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityLabel(glance)
        .accessibilityHint("Opens Morse")
    }
}
