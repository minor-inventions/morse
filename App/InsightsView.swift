import AppKit
import MorseCore
import SwiftUI

/// The Insights page (spec #251, board P1–P4): a printout of `% morse stats` on a monospaced
/// grid. `InsightsPage` prints every number from the daily counts file; this lays them out.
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
            let columns = Int((space.size.width - Page.leading - Page.trailing) / Page.cell)
            let roomy = columns >= Page.roomy
            // A line ends a gap and the companion before the apps, or the page's edge.
            let room = columns - Page.tape - Page.companionCells - 2 - (roomy ? Page.apps + 2 : 0)
            let readout = InsightsPage(
                model.totals, taught: taught, calendar: calendar, tapeWidest: max(room, Tape.widest))
            VStack(alignment: .leading, spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(spacing: Page.cell) {
                            Text("%").foregroundStyle(Page.quiet)
                            Text("morse stats").font(Page.strong)
                        }
                        .frame(height: Page.row)
                        .accessibilityElement(children: .combine)
                        .accessibilityAddTraits(.isHeader)
                        gap()
                        if readout.isEmpty { nothingYet } else { printout(readout, roomy: roomy) }
                    }
                    .padding(.leading, Page.leading)
                    .padding(.trailing, Page.trailing)
                    .padding(.top, Page.top)
                    .padding(.bottom, Page.row)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .scrollIndicators(.automatic)
                foot
            }
        }
        .font(Page.text)
        .foregroundStyle(Page.ink)
        .background(Page.ground)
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

    private func printout(_ readout: InsightsPage, roomy: Bool) -> some View {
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
                readout: readout, roomy: roomy, hovered: $hovered,
                appName: { name(of: $0) })
        }
    }

    // MARK: Pieces

    /// The hero: words a minute and what they were measured from, or when they'll show.
    @ViewBuilder private func speed(_ readout: InsightsPage) -> some View {
        if let speed = readout.wordsPerMinute {
            VStack(alignment: .leading, spacing: 0) {
                Text(speed, format: .number)
                    .font(Page.hero(dark: scheme == .dark))
                    .monospacedDigit()
                    .fixedSize()
                    .offset(Page.heroNudge)
                    .frame(height: 5.5 * Page.row, alignment: .topLeading)
                Text("words a minute").font(Page.subhead).frame(height: 2 * Page.row)
                gap(0.5)
                rows(readout.measured).foregroundStyle(Page.quiet)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(speed) words a minute, measured from your speech this week")
        } else {
            VStack(alignment: .leading, spacing: 0) {
                Text("Words a minute").font(Page.subhead).frame(height: 2 * Page.row)
                Text("shows after 2 minutes of talking.").foregroundStyle(Page.quiet).frame(height: Page.row)
            }
            // The speed's rows stay the same, so what's below keeps its place on the grid.
            .frame(height: 10 * Page.row, alignment: .top)
            .accessibilityElement(children: .combine)
        }
    }

    /// This week's key: value lines, then today.
    private func week(_ readout: InsightsPage) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                Text("This week").font(Page.strong).frame(width: cells(Page.key), alignment: .leading)
                Text(readout.range).foregroundStyle(Page.quiet)
            }
            .frame(height: Page.row)
            .accessibilityElement(children: .combine)
            gap()
            line("Words", readout.words, readout.comparison)
            line("Dictations", readout.dictations, readout.dictationsToday)
            line("Code names", readout.codeNames, "spelled right")
            line("Taught", readout.taught, readout.taughtNoun)
            gap()
            HStack(spacing: 0) {
                Text("Today").foregroundStyle(Page.quiet).frame(width: cells(Page.key), alignment: .leading)
                if let mark = readout.today {
                    TapeLine(marks: [mark], scale: .page).padding(.trailing, cells(2))
                }
                Text(readout.todayWords) + Text(" so far").foregroundStyle(Page.quiet)
            }
            .frame(height: Page.row)
            .accessibilityElement(children: .combine)
        }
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
            Text(readout.totalWords).padding(.trailing, cells(2))
            Text(readout.talked).foregroundStyle(Page.quiet)
        }
        .lineLimit(1)
        .frame(height: Page.row)
        .accessibilityElement(children: .combine)
    }

    /// The privacy line on the page's last row; in dark, a quiet prompt waits at its start.
    private var foot: some View {
        HStack(spacing: 0) {
            if scheme == .dark { Text("%").foregroundStyle(Page.quiet).accessibilityHidden(true) }
            Spacer(minLength: Page.cell)
            Text("These numbers stay on this Mac. Clearing Morse history clears them.")
                .font(Page.foot).foregroundStyle(Page.quiet)
            InsightsShareButton(totals: model.totals).padding(.leading, Look.Space.x16)
        }
        .frame(height: Page.row)
        .padding(.leading, Page.leading)
        .padding(.trailing, Page.trailing)
        .padding(.top, Page.row / 2)
        .padding(.bottom, Look.Space.x32 + Look.Space.x2)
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
