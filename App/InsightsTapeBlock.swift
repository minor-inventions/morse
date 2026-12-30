import MorseShell
import SwiftUI

/// The Insights page's tape: one line per week with its first day and its words, the apps
/// this week beside it, under it or (in the spread) on the other page, and the key. Pointing
/// at a day shows its words and dictations right under it.
struct InsightsTapeBlock: View {
    /// Where this week's apps go: beside the tape, under it, or not here (the spread's left page).
    enum Apps { case beside, below, elsewhere }

    let readout: InsightsPage
    let apps: Apps
    /// The width this block gets, in cells.
    let columns: Int
    /// Each week's label and total on a row above its marks (`InsightsLayout.stacksTape`).
    let stacked: Bool
    @Binding var hovered: Date?
    let appName: (String) -> String

    private typealias Page = Look.Print.Page

    var body: some View {
        let under = columns - Page.tape
        // Under a tape longer than the apps, the key runs below both (board P1); beside a
        // short tape it fits the room the apps leave, shortened if it must.
        let below = readout.apps.isEmpty || readout.lines.count >= readout.apps.count + 1
        let beside = InsightsPage.key(room: under - (readout.apps.isEmpty ? 0 : Page.apps + 2))
        VStack(alignment: .leading, spacing: 0) {
            switch apps {
            case .beside:
                HStack(alignment: .top, spacing: 0) {
                    VStack(alignment: .leading, spacing: 0) {
                        lines
                        if !below { key(beside) }
                    }
                    Spacer(minLength: cells(2))
                    if !readout.apps.isEmpty { InsightsApps(readout: readout, appName: appName) }
                }
                if below { key(InsightsPage.key(room: under)) }
            case .elsewhere:
                lines
                key(InsightsPage.key(room: under))
            case .below:
                // Too narrow to indent the key under the marks: it starts at the margin.
                lines
                key(InsightsPage.key(room: columns), indent: false)
                if !readout.apps.isEmpty {
                    gap
                    InsightsApps(readout: readout, appName: appName)
                }
            }
        }
    }

    private var lines: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(readout.lines.enumerated()), id: \.offset) { _, line in
                Group {
                    if stacked {
                        // Too narrow for both on a row: the label and total, then the marks from the margin.
                        VStack(alignment: .leading, spacing: 0) {
                            label(line).frame(height: Page.row)
                            marks(line).frame(height: Page.row)
                            if line.isThisWeek, let number = readout.milestone {
                                crossed(number).frame(height: Page.row)
                            }
                        }
                    } else {
                        HStack(spacing: 0) {
                            label(line)
                            Color.clear.frame(width: cells(Page.tape - Page.total - Page.totalWidth))
                            marks(line)
                        }
                        .frame(height: Page.row)
                    }
                }
                .zIndex(line.days.contains { $0.date == hovered } ? 1 : 0)
                .accessibilityElement(children: .contain)
                .accessibilityLabel(line.spoken)
            }
        }
    }

    /// "3 Dec   8,034", or "This week" in bold.
    private func label(_ line: InsightsPage.Line) -> some View {
        HStack(spacing: 0) {
            Text(line.label).frame(width: cells(Page.total), alignment: .leading)
            Text(line.words).font(Font(Page.figures)).lineLimit(1).minimumScaleFactor(0.65)
                .frame(width: cells(Page.totalWidth), alignment: .trailing)
        }
        .font(line.isThisWeek ? Page.strong : Page.text)
        .foregroundStyle(line.isThisWeek ? Page.ink : Page.quiet)
        .accessibilityHidden(true)
    }

    /// A week's marks and their hover targets; this week's with the companion, and the
    /// milestone above it on its day (under it when the tape is stacked).
    private func marks(_ line: InsightsPage.Line) -> some View {
        let number = line.isThisWeek && !stacked ? readout.milestone : nil
        return TapeLine(
            marks: line.days.map(\.mark), scale: .page, companion: line.isThisWeek,
            hovered: line.days.first { $0.date == hovered }?.mark.start, looksUp: number != nil,
            celebration: line.isThisWeek ? readout.celebration : nil
        )
        .overlay(alignment: .topLeading) { pointers(line) }
        .overlay(alignment: .topLeading) { number.map { milestone($0, after: line) } }
        .zIndex(1)
    }

    /// Board frame P5: "crossed 100,000 today" on the row above the companion, starting where
    /// it does, or past last week's marks when that line runs longer. Only on the crossing day;
    /// the page's other days leave it out.
    private func milestone(_ number: String, after line: InsightsPage.Line) -> some View {
        func end(_ line: InsightsPage.Line?) -> Int { line?.days.last.map { $0.mark.start + $0.mark.cells } ?? 0 }
        let above = readout.lines.dropLast().last
        let cells = max(end(line), end(above))
        return crossed(number)
            .frame(height: Page.row)
            .offset(x: TapeScale.page.companionStart(after: cells), y: -Page.row)
            .allowsHitTesting(false)
    }

    /// "crossed 100,000 today".
    private func crossed(_ number: String) -> some View {
        (Text("crossed ") + Text(number).font(Page.strong) + Text(" today"))
            .fixedSize()
            .accessibilityLabel("Crossed \(number) words today")
    }

    /// Hover targets over each day, and the hovered day's tooltip hanging under it.
    private func pointers(_ line: InsightsPage.Line) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(line.days, id: \.mark.start) { day in
                Color.clear
                    .frame(width: CGFloat(day.mark.cells) * Page.cell, height: Page.row)
                    .contentShape(Rectangle())
                    .onHover { inside in
                        if inside { hovered = day.date } else if hovered == day.date { hovered = nil }
                    }
                    .offset(x: CGFloat(day.mark.start) * Page.cell)
                    .accessibilityElement()
                    .accessibilityLabel(day.tip)
                if day.date == hovered {
                    let end = CGFloat(day.mark.start + day.mark.cells) * Page.cell - Page.tipInset
                    // Its right edge under the mark's end, but never left of the page's margin
                    // (where the week's label starts), or an early day's tip runs under the sidebar.
                    let room = stacked ? 0 : cells(Page.tape)
                    Color.clear.frame(width: 0, height: 0)
                        .overlay(alignment: .topLeading) {
                            InsightsTip(text: day.tip)
                                .alignmentGuide(.leading) { min($0.width - end, room) }
                        }
                        .offset(y: Page.row / 2 + Page.tipInset)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
        }
    }

    /// What a dot, a dash and a gap mean: one line where it fits, else one item a line.
    @ViewBuilder private func key(_ key: InsightsPage.Key, indent: Bool = true) -> some View {
        let stacked = !key.oneRow
        let items = key.items.map { item in
            HStack(spacing: 0) {
                TapeLine(marks: item.marks, scale: .page, color: Page.quiet)
                    .frame(width: stacked ? cells(Page.legend) : nil, alignment: .leading)
                    .padding(.trailing, stacked ? 0 : Page.cell)
                Text(item.text).foregroundStyle(Page.quiet)
            }
            .frame(height: Page.row)
        }
        Group {
            if stacked {
                VStack(alignment: .leading, spacing: 0) { ForEach(items.indices, id: \.self) { items[$0] } }
            } else {
                HStack(spacing: cells(InsightsPage.Key.spacing)) { ForEach(items.indices, id: \.self) { items[$0] } }
            }
        }
        .padding(.top, Page.row)
        .padding(.leading, indent ? cells(Page.tape) : 0)
        .accessibilityElement(children: .combine)
    }

    private var gap: some View { Color.clear.frame(height: Page.row) }

    private func cells(_ count: Int) -> CGFloat { CGFloat(count) * Page.cell }
}

/// "Dictations by app": this week's apps, most first. Beside or under the tape, or on the
/// spread's left page.
struct InsightsApps: View {
    let readout: InsightsPage
    let appName: (String) -> String

    private typealias Page = Look.Print.Page

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !readout.apps.isEmpty {
                Text("Dictations by app").font(Page.strong)
                    .frame(height: Page.row)
                    .accessibilityAddTraits(.isHeader)
                ForEach(readout.apps, id: \.bundleID) { app in
                    HStack(spacing: 0) {
                        Text(appName(app.bundleID)).foregroundStyle(Page.quiet).lineLimit(1)
                            .truncationMode(.middle)
                            .frame(width: cells(Page.appName), alignment: .leading)
                        Text(app.dictations).font(Font(Page.figures)).lineLimit(1).minimumScaleFactor(0.65)
                            .frame(width: cells(Page.apps - Page.appName), alignment: .trailing)
                    }
                    .frame(height: Page.row)
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .frame(width: cells(Page.apps), alignment: .leading)
    }

    private func cells(_ count: Int) -> CGFloat { CGFloat(count) * Page.cell }
}

/// The tooltip under a hovered day: like the Mac's own, drawn here so it sits right under
/// the mark (board frame P1) and shows in snapshots.
private struct InsightsTip: View {
    let text: String

    var body: some View {
        Text(text)
            .font(Look.Print.Page.tip)
            .monospacedDigit()
            .foregroundStyle(Look.ink)
            .padding(.horizontal, Look.Space.x6)
            .padding(.vertical, Look.Space.x4)
            .background(Look.sheet, in: RoundedRectangle(cornerRadius: Look.Radius.xs))
            .overlay(RoundedRectangle(cornerRadius: Look.Radius.xs).strokeBorder(Look.rule))
            .shadow(color: Look.Float.color, radius: Look.Space.x6, y: Look.Space.x2)
            .fixedSize()
    }
}
