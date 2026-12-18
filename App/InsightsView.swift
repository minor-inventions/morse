import AppKit
import MorseShell
import SwiftUI

/// The Insights page (spec #251, board P1–P4): a printout of `% morse stats` on a monospaced
/// grid. `InsightsPage` prints every number from the daily counts file; this lays them out.
/// `InsightsLayout` says how it fits: from `spread` columns a spread (this week on the left page,
/// every week's tape on the right), narrower one column, never wider than `measure`. At the
/// narrowest a week's label sits above its marks, and a line too long wraps; none is cut short.
/// Only the tape companion celebrates a milestone.
struct InsightsView: View {
    let model: AppModel
    @State private var taught = 0
    @State private var hovered: Date?
    @Environment(\.calendar) private var calendar
    @Environment(\.colorScheme) private var scheme

    private typealias Page = Look.Print.Page

    var body: some View {
        GeometryReader { space in
            let layout = InsightsLayout(columns: Int((space.size.width - Page.leading - Page.trailing) / Page.cell))
            let columns = layout.columns
            let readout = InsightsPage(
                model.totals, taught: taught, calendar: calendar, tapeWidest: layout.tapeWidest)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    title
                    gap()
                    if readout.isEmpty {
                        nothingYet(layout)
                        gap(2)
                        privacy
                    } else if layout.isSpread {
                        spreadPages(readout, layout: layout)
                    } else {
                        printout(readout, layout: layout)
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
    private func nothingYet(_ layout: InsightsLayout) -> some View {
        let keys = model.keys
        let key = AppDefaults.launch == .companion ? nil : (keys.separate ? keys.hold : keys.one)
        let label = HStack(spacing: 0) {
            Text("This week").font(Page.strong).frame(width: cells(Page.total), alignment: .leading)
            Text(0, format: .number).foregroundStyle(Page.quiet)
                .frame(width: cells(Page.totalWidth), alignment: .trailing)
        }
        let blank = TapeLine(marks: [], scale: .page, companion: true, blankCells: Page.blankTape)
        return VStack(alignment: .leading, spacing: 0) {
            printed([.init(InsightsPage.nothingYet(key: key?.label))], width: layout.columns)
            gap()
            Group {
                if layout.stacksTape {
                    VStack(alignment: .leading, spacing: 0) {
                        label.frame(height: Page.row)
                        blank
                    }
                } else {
                    HStack(spacing: 0) {
                        label.padding(.trailing, cells(Page.tape - Page.total - Page.totalWidth))
                        blank
                    }
                    .frame(height: Page.row)
                }
            }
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
    private func spreadPages(_ readout: InsightsPage, layout: InsightsLayout) -> some View {
        HStack(alignment: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                speed(readout, width: InsightsLayout.side)
                gap()
                week(readout, width: InsightsLayout.side)
                if !readout.apps.isEmpty {
                    gap(2)
                    InsightsApps(readout: readout, appName: { name(of: $0) })
                }
            }
            .frame(width: cells(InsightsLayout.side), alignment: .leading)
            VerticalHairline()
                .frame(maxHeight: .infinity)
                .padding(.horizontal, cells(InsightsLayout.gutter))
            VStack(alignment: .leading, spacing: 0) {
                since(readout, width: layout.pane)
                gap()
                InsightsTapeBlock(
                    readout: readout, apps: .elsewhere, columns: layout.pane, stacked: false, hovered: $hovered,
                    appName: { name(of: $0) })
                gap(2)
                privacy
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func printout(_ readout: InsightsPage, layout: InsightsLayout) -> some View {
        let columns = layout.columns
        return VStack(alignment: .leading, spacing: 0) {
            if layout.isRoomy {
                HStack(alignment: .top, spacing: 0) {
                    speed(readout, width: Page.keys).frame(width: cells(Page.keys), alignment: .leading)
                    week(readout, width: columns - Page.keys)
                }
            } else {
                speed(readout, width: columns)
                gap()
                week(readout, width: columns)
            }
            gap()
            since(readout, width: columns)
            gap()
            InsightsTapeBlock(
                readout: readout, apps: layout.isRoomy ? .beside : .below, columns: columns,
                stacked: layout.stacksTape, hovered: $hovered, appName: { name(of: $0) })
        }
    }

    // MARK: Pieces

    /// The hero: words a minute and what they were measured from; before there's a speed,
    /// this week's words, with when the speed shows and how far along it is. `width` cells.
    private func speed(_ readout: InsightsPage, width: Int) -> some View {
        // A number wider than the column (a big week in the narrowest window) prints smaller.
        let size = min(
            readout.wordsPerMinute == nil ? Page.heroWordsSize : Page.heroSize,
            cells(width) / (CGFloat(readout.hero.count) * CGFloat(Page.advance) * Page.cell / 14))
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
            rows(readout.measured, width: width).foregroundStyle(Page.quiet)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            "\(readout.hero) \(readout.heroLabel). \(readout.measured.replacingOccurrences(of: "\n", with: " "))")
    }

    /// This week's key: value lines, then today, `width` cells wide. What doesn't fit beside
    /// a key goes on the row under it, at the value's column.
    private func week(_ readout: InsightsPage, width: Int) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            // With the week's words as the hero, the Words row's comparison follows the range.
            printed(
                [.init("This week"), .init(readout.range, column: Page.key)]
                    + (readout.weekNote.map { [.init($0, joiner: " · ")] } ?? []),
                width: width, indent: Page.key, inks: [.strong, .quiet, .quiet])
            gap()
            ForEach(readout.rows, id: \.key) { row in
                printed(
                    [
                        .init(row.key), .init(row.value, column: Page.key),
                        .init(row.note, column: Page.key + Page.value),
                    ],
                    width: width, indent: Page.key, inks: [.quiet, .ink, .quiet])
            }
            if let todayWords = readout.todayWords {
                gap()
                let marked = readout.today.map { $0.cells + 2 } ?? 0
                let fits = Double(Page.key + marked) + Double(todayWords.count + 7) * Page.advance <= Double(width)
                let words = Text(todayWords) + Text(" so far").foregroundStyle(Page.quiet)
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 0) {
                        Text("Today").foregroundStyle(Page.quiet).frame(width: cells(Page.key), alignment: .leading)
                        if let mark = readout.today {
                            TapeLine(marks: [mark], scale: .page).padding(.trailing, cells(2))
                        }
                        if fits { words }
                    }
                    .frame(height: Page.row)
                    // Too long beside the mark: the words go under it, at the value's column.
                    if !fits { words.fixedSize().padding(.leading, cells(Page.key)).frame(height: Page.row) }
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    /// "Since 1 Sep   100,214 words  talked on 74 of 107 days", on as many rows as `width` needs.
    private func since(_ readout: InsightsPage, width: Int) -> some View {
        printed(
            [.init(readout.since)] + (readout.totalWords.map { [.init($0, gap: 3)] } ?? [])
                + [.init(readout.talked, gap: readout.totalWords == nil ? 3 : 2)],
            width: width, inks: [.strong] + (readout.totalWords == nil ? [] : [.ink]) + [.quiet])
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

    /// Text broken where the readout breaks it, a row a line, and wherever `width` makes it.
    private func rows(_ text: String, width: Int) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(text.split(separator: "\n").enumerated()), id: \.offset) { _, part in
                printed([.init(String(part))], width: width)
            }
        }
    }

    /// `pieces` on the grid, as many rows as `width` cells need (`InsightsLayout.flow`), each
    /// piece in its ink (`inks[piece]`, else the surrounding one). Nothing is shortened.
    private func printed(
        _ pieces: [InsightsLayout.Piece], width: Int, indent: Int = 0, inks: [PrintInk] = []
    ) -> some View {
        let rows = InsightsLayout.flow(pieces, width: width, indent: indent, advance: Page.advance)
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(rows.indices, id: \.self) { index in
                // Side by side as the grid sets them: a run fills to the next one's column, or
                // leaves its gap; text keeps its own width, as it always has.
                let row = rows[index]
                HStack(spacing: 0) {
                    ForEach(row.indices, id: \.self) { at in
                        let run = row[at]
                        let next = at + 1 < row.count ? row[at + 1] : nil
                        (run.piece < inks.count ? inks[run.piece].text(run.text) : Text(run.text))
                            .fixedSize()
                            .frame(
                                minWidth: next.map { $0.anchored ? CGFloat($0.start - run.start) * Page.cell : 0 },
                                alignment: .leading
                            )
                            .padding(.trailing, next.map { cells($0.gap) } ?? 0)
                    }
                }
                .padding(.leading, CGFloat(row.first?.start ?? 0) * Page.cell)
                .frame(height: Page.row, alignment: .leading)
            }
        }
        .accessibilityElement(children: .combine)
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

/// How a piece of a printed line is set: bold, in ink, or quiet.
private enum PrintInk {
    case strong, ink, quiet

    func text(_ string: String) -> Text {
        switch self {
        case .strong: Text(string).font(Look.Print.Page.strong)
        case .ink: Text(string)
        case .quiet: Text(string).foregroundStyle(Look.Print.Page.quiet)
        }
    }
}
