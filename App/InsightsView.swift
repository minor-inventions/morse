import AppKit
import MorseShell
import SwiftUI

/// The Insights page (spec #251, board P1–P4): a printout of `% morse stats` on a monospaced
/// grid. `InsightsPage` prints every number from the daily counts file; this lays them out.
/// From `Page.spread` columns it's a spread: this week on the left page, every week's tape on
/// the right; narrower, one column. It never grows past `Page.measure`.
/// Nothing moves but the companion's eyes on a milestone day (`TapeLine`'s `looksUp`).
struct InsightsView: View {
    let model: AppModel
    @State private var taught = 0
    @State private var hovered: Date?
    @Environment(\.calendar) private var calendar
    @Environment(\.colorScheme) private var scheme

    private typealias Page = Look.Print.Page

    var body: some View {
        GeometryReader { space in
            let columns = min(Int((space.size.width - Page.leading - Page.trailing) / Page.cell), Page.measure)
            let spread = columns >= Page.spread
            let roomy = columns >= Page.roomy
            // The tape's own width: the right page in a spread, else the whole column.
            let pane = spread ? columns - Page.side - 2 * Page.gutter : columns
            // A line ends a gap and the companion before the apps, or the page's edge.
            let room = pane - Page.tape - Page.companionCells - 2 - (roomy && !spread ? Page.apps + 2 : 0)
            let readout = InsightsPage(
                model.totals, taught: taught, calendar: calendar, tapeWidest: max(room, Tape.widest))
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    title
                    gap()
                    if readout.isEmpty {
                        nothingYet
                        gap(2)
                        privacy
                    } else if spread {
                        spreadPages(readout, pane: pane)
                    } else {
                        printout(readout, roomy: roomy, columns: columns)
                        // The privacy line follows the printout: a short week doesn't leave it out on its own.
                        gap(2)
                        privacy
                    }
                }
                .frame(maxWidth: CGFloat(columns) * Page.cell, alignment: .leading)
                .padding(.leading, Page.leading)
                .padding(.trailing, Page.trailing)
                .padding(.top, Page.top)
                .padding(.bottom, Look.Space.x32)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollIndicators(.automatic)
        }
        .font(Page.text)
        .foregroundStyle(Page.ink)
        .ignoresSafeArea(.container, edges: .top)
        .toolbar { ToolbarSteady() }
        .transaction { $0.animation = nil }
        // Dictionary is a page of this window: coming back here reads the file again.
        .task { taught = AppDefaults.dictionary.words.load().entries.count }
        #if DEBUG
            .onChange(of: model.snapshotInsightsDay, initial: true) { _, day in hovered = day }
        #endif
    }

    // MARK: States

    /// Board frame P4: the hint with the user's own key, and an empty line.
    private var nothingYet: some View {
        let keys = model.keys
        let key = keys.separate ? keys.hold : keys.one
        return VStack(alignment: .leading, spacing: 0) {
            Text(InsightsPage.nothingYet(key: key?.label)).frame(height: Page.row)
            gap()
            HStack(spacing: 0) {
                Text("This week").font(Page.strong).frame(width: cells(Page.total), alignment: .leading)
                Text(0, format: .number).foregroundStyle(Page.quiet)
                    .frame(width: cells(Page.totalWidth), alignment: .trailing)
                    .padding(.trailing, cells(Page.tape - Page.total - Page.totalWidth))
                TapeLine(marks: [], scale: .page, companion: true, blankCells: Page.blankTape)
            }
            .frame(height: Page.row)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("This week, no words")
        }
    }

    /// `% morse stats`, with Share… at the printout's right edge (not the window's).
    private var title: some View {
        HStack(spacing: Page.cell) {
            Text("%").foregroundStyle(Page.quiet)
            Text("morse stats").font(Page.strong).accessibilityAddTraits(.isHeader)
            Spacer(minLength: Page.cell)
            InsightsShareButton(totals: model.totals)
        }
        .frame(minHeight: Page.row)
    }

    /// Wide windows: this week on the left page (the speed, the week, its apps), every week
    /// since the first on the right, a hairline between them.
    private func spreadPages(_ readout: InsightsPage, pane: Int) -> some View {
        HStack(alignment: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                speed(readout)
                gap()
                week(readout)
                if !readout.apps.isEmpty {
                    gap(2)
                    InsightsApps(readout: readout, appName: { name(of: $0) })
                }
            }
            .frame(width: cells(Page.side), alignment: .leading)
            VerticalHairline()
                .frame(maxHeight: .infinity)
                .padding(.horizontal, cells(Page.gutter))
            VStack(alignment: .leading, spacing: 0) {
                since(readout)
                gap()
                InsightsTapeBlock(
                    readout: readout, apps: .elsewhere, columns: pane, hovered: $hovered,
                    appName: { name(of: $0) })
                gap(2)
                privacy
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func printout(_ readout: InsightsPage, roomy: Bool, columns: Int) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if roomy {
                HStack(alignment: .top, spacing: 0) {
                    speed(readout).frame(width: cells(Page.keys), alignment: .leading)
                    week(readout)
                }
            } else {
                speed(readout)
                gap()
                week(readout)
            }
            gap()
            since(readout)
            gap()
            InsightsTapeBlock(
                readout: readout, apps: roomy ? .beside : .below, columns: columns, hovered: $hovered,
                appName: { name(of: $0) })
        }
    }

    // MARK: Pieces

    /// The hero: words a minute and what they were measured from; before there's a speed,
    /// this week's words, with when the speed shows and how far along it is.
    private func speed(_ readout: InsightsPage) -> some View {
        let size = readout.wordsPerMinute == nil ? Page.heroWordsSize : Page.heroSize
        let scale = size / Page.heroSize
        return VStack(alignment: .leading, spacing: 0) {
            Text(readout.hero)
                .font(Page.hero(dark: scheme == .dark, size: size))
                .monospacedDigit()
                .fixedSize()
                .offset(x: Page.heroNudge.width * scale, y: Page.heroNudge.height * scale)
                .frame(height: (readout.wordsPerMinute == nil ? 4 : 5.5) * Page.row, alignment: .topLeading)
            Text(readout.heroLabel).font(Page.subhead).frame(height: 2 * Page.row)
            gap(0.5)
            rows(readout.measured).foregroundStyle(Page.quiet)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            "\(readout.hero) \(readout.heroLabel). \(readout.measured.replacingOccurrences(of: "\n", with: " "))")
    }

    /// This week's key: value lines, then today.
    private func week(_ readout: InsightsPage) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            // With the week's words as the hero, the Words row's comparison follows the range.
            header(readout, note: readout.weekNote.map { " · \($0)" })
            gap()
            ForEach(readout.rows, id: \.key) { line($0.key, $0.value, $0.note) }
            if let todayWords = readout.todayWords {
                gap()
                HStack(spacing: 0) {
                    Text("Today").foregroundStyle(Page.quiet).frame(width: cells(Page.key), alignment: .leading)
                    if let mark = readout.today {
                        TapeLine(marks: [mark], scale: .page).padding(.trailing, cells(2))
                    }
                    Text(todayWords) + Text(" so far").foregroundStyle(Page.quiet)
                }
                .frame(height: Page.row)
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func header(_ readout: InsightsPage, note: String?) -> some View {
        HStack(spacing: 0) {
            Text("This week").font(Page.strong).frame(width: cells(Page.key), alignment: .leading)
            Text(readout.range).foregroundStyle(Page.quiet)
            if let note { Text(note).foregroundStyle(Page.quiet) }
        }
        .lineLimit(1)
        .frame(height: Page.row)
        .accessibilityElement(children: .combine)
    }

    private func line(_ key: String, _ value: String, _ note: String) -> some View {
        HStack(spacing: 0) {
            Text(key).foregroundStyle(Page.quiet).frame(width: cells(Page.key), alignment: .leading)
            Text(value).frame(minWidth: cells(Page.value), alignment: .leading)
            Text(note).foregroundStyle(Page.quiet)
        }
        .lineLimit(1)
        .frame(height: Page.row)
        .accessibilityElement(children: .combine)
    }

    /// "Since 1 Sep   100,214 words  talked on 74 of 107 days".
    private func since(_ readout: InsightsPage) -> some View {
        HStack(spacing: 0) {
            Text(readout.since).font(Page.strong).padding(.trailing, cells(3))
            if let total = readout.totalWords { Text(total).padding(.trailing, cells(2)) }
            Text(readout.talked).foregroundStyle(Page.quiet)
        }
        .lineLimit(1)
        .frame(height: Page.row)
        .accessibilityElement(children: .combine)
    }

    /// The privacy line, printed as the printout's last line: a comment, like the `%` prompt.
    private var privacy: some View {
        let line = "These numbers stay on this Mac. Clearing Morse history clears them."
        return Text("# \(line)")
            .font(Page.foot).foregroundStyle(Page.quiet)
            .frame(minHeight: Page.row)
            .accessibilityLabel(line)
    }

    // MARK: Grid

    private func cells(_ count: Int) -> CGFloat { CGFloat(count) * Page.cell }

    private func gap(_ rows: CGFloat = 1) -> some View { Color.clear.frame(height: rows * Page.row) }

    /// Text broken where the readout breaks it, a row a line.
    private func rows(_ text: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(text.split(separator: "\n").enumerated()), id: \.offset) { _, part in
                Text(part).frame(height: Page.row)
            }
        }
    }

    /// An app's name: what history last called it, else what the Mac calls it.
    private func name(of bundleID: String) -> String {
        if let entry = model.recent.entries.last(where: { $0.bundleID == bundleID && !$0.app.isEmpty }) {
            return entry.app
        }
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
        }
        return bundleID
    }
}
