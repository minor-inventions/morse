import AppKit
import MorseShell
import SwiftUI

/// `InsightsPage` supplies the numbers. The tape sets the grid and Allo sets the line breaks.
/// `InsightsLayout` says how it fits: from `spread` columns a spread (this week on the left page,
/// every week's tape on the right), narrower one column, never wider than `measure`. At the
/// narrowest a week's label sits above its marks, and a line too long wraps; none is cut short.
/// Only the tape companion celebrates a milestone.
struct InsightsView: View {
    let model: AppModel
    @State private var taught = 0
    @State private var hovered: Date?
    @Environment(\.calendar) private var calendar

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
                        gap()
                        privacy
                    } else if layout.isSpread {
                        spreadPages(readout, layout: layout)
                    } else {
                        printout(readout, layout: layout)
                        // The privacy line follows the printout: a short week doesn't leave it out on its own.
                        gap()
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

    /// Keep Share at the trailing edge of the content.
    private var title: some View {
        HStack(spacing: Page.cell) {
            Text("Insights").font(Look.pageTitle).accessibilityAddTraits(.isHeader)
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
                    gap()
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
                gap()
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
                    speed(readout, width: Page.keys - InsightsLayout.gutter)
                        .padding(.trailing, cells(InsightsLayout.gutter))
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
        VStack(alignment: .leading, spacing: Look.Space.x4) {
            Text(readout.hero)
                .font(Page.hero)
                .tracking(-2)
                .lineLimit(1)
                .minimumScaleFactor(0.3)
                .fixedSize(horizontal: false, vertical: true)
            Text(readout.heroLabel).font(Look.pageTitle)
            Text(readout.measured.replacingOccurrences(of: "\n", with: " "))
                .font(Page.foot)
                .foregroundStyle(Page.quiet)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(width: cells(width), alignment: .leading)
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
            Color.clear.frame(height: Look.Space.x8)
            ForEach(readout.rows, id: \.key) { row in
                printed(
                    [
                        .init(row.key), .init(row.value, column: Page.key),
                        .init(row.note, column: Page.key + Page.value, gap: 2),
                    ],
                    width: width, indent: Page.key, inks: [.quiet, .number, .quiet])
            }
            if let todayWords = readout.todayWords {
                gap()
                let marked = readout.today.map { $0.cells + 2 } ?? 0
                let fits = PrintInk.ink.width(todayWords + " so far") <= cells(width - Page.key - marked)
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
                    if !fits { words.padding(.leading, cells(Page.key)).frame(minHeight: Page.row) }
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

    private var privacy: some View {
        Text("These numbers stay on this Mac. Clearing Morse history clears them.")
            .font(Page.foot).foregroundStyle(Page.quiet)
            .frame(minHeight: Page.row)
    }

    // MARK: Grid

    private func cells(_ count: Int) -> CGFloat { CGFloat(count) * Page.cell }

    private func gap(_ rows: CGFloat = 1) -> some View { Color.clear.frame(height: rows * Page.row) }

    /// `pieces` on the grid, as many rows as `width` cells need (`InsightsLayout.flow`), each
    /// piece in its ink (`inks[piece]`, else the surrounding one). Nothing is shortened.
    private func printed(
        _ pieces: [InsightsLayout.Piece], width: Int, indent: Int = 0, inks: [PrintInk] = []
    ) -> some View {
        func ink(_ index: Int) -> PrintInk { index < inks.count ? inks[index] : .ink }
        let rows = InsightsLayout.flow(pieces, width: width, indent: indent) { index, text in
            ink(index).width(text) / Page.cell
        }
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(rows.indices, id: \.self) { index in
                // Side by side as the grid sets them: a run fills to the next one's column, or
                // leaves its gap; text keeps its own width, as it always has.
                let row = rows[index]
                HStack(spacing: 0) {
                    ForEach(row.indices, id: \.self) { at in
                        let run = row[at]
                        let next = at + 1 < row.count ? row[at + 1] : nil
                        ink(run.piece).text(run.text)
                            .fixedSize()
                            .frame(minWidth: ink(run.piece) == .number ? cells(Page.value) : 0, alignment: .trailing)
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
    case strong, ink, quiet, number

    private typealias Page = Look.Print.Page

    func width(_ string: String) -> CGFloat {
        let face = self == .strong ? Page.medium : (self == .number ? Page.figures : Page.regular)
        let measured = ceil((string as NSString).size(withAttributes: [.font: face]).width)
        return self == .number ? max(measured, CGFloat(Page.value) * Page.cell) : measured
    }

    func text(_ string: String) -> Text {
        switch self {
        case .strong: Text(string).font(Look.Print.Page.strong)
        case .number: Text(string).font(Font(Page.figures))
        case .ink: Text(string)
        case .quiet: Text(string).foregroundStyle(Look.Print.Page.quiet)
        }
    }
}
