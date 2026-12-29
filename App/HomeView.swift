import MorseDictation
import MorseMacPaste
import MorseShell
import SwiftUI

/// The main window owns these positions across visits to Settings. A hidden history
/// should never keep handling keyboard commands or present its own sheets.
@MainActor @Observable final class HistoryPage {
    var filteredAppID: String?
    var selected: RecentDictations.Entry.ID?
    var copied: RecentDictations.Entry.ID?
    var offset: CGFloat = 0
}

/// The dictation history, kept on this Mac for a week. Chats can stay longer (`MemorySettings`).
struct HomeView: View {
    @Bindable var model: AppModel
    @Bindable var state: HistoryPage
    let settings: () -> Void
    @State private var position = ScrollPosition()
    private let scope = HistorySearch.Scope.dictations
    @State private var polishEntry: RecentDictations.Entry?
    @State private var copyRevision = 0
    @State private var showingHistoryFailure = false
    @State private var showingHistoryRecovery = false
    @State private var confirmingClear = false
    @State private var confirmingStopKeeping = false
    @State private var hasOwnWords = true
    @AppStorage(HomeTips.closedKey, store: AppDefaults.shared) private var closedTips = ""
    @FocusState private var focus: Focus?
    @Environment(\.calendar) private var calendar

    private enum Focus { case results }

    var body: some View {
        let hasEntries = model.recent.entries.contains(where: scope.includes)
        let apps = HistorySearch.apps(in: model.recent)
        let app = apps.first { $0.id == state.filteredAppID }
        return ScrollViewReader { scroll in
            GeometryReader { space in
                let inset = Look.inset(for: space.size.width)
                let matches = HistorySearch(
                    model.recent, query: "", scope: scope, bundleID: app?.id, calendar: calendar)
                // History's own numbers beside it, when the page is wide enough for both.
                let wide =
                    hasEntries && space.size.width - 2 * inset - Look.panelWidth >= HomeColumn.minPageWidth
                let insights = wide ? InsightsSummary(model.totals, calendar: calendar) : nil
                let tip = tips.tip
                let place = HomeTips.place(
                    hasEntries: hasEntries, columnShown: wide, searching: app != nil)
                HStack(alignment: .top, spacing: 0) {
                    VStack(alignment: .leading, spacing: 0) {
                        let compact = inset == Look.formMargin
                        FeatureHeader(
                            model: model, page: .home, enabled: $model.dictationEnabled, inset: inset,
                            empty: !hasEntries
                        ) {
                            HStack(spacing: Look.Space.x8) {
                                if !apps.isEmpty { appFilter(apps, selected: app, compact: compact) }
                                historyControls
                                Button(action: settings) {
                                    PaperTrigger(open: false) { Image(systemName: "gearshape") }
                                }.buttonStyle(.plain)
                                    .help("Dictation settings").accessibilityLabel("Dictation settings")
                            }
                            .buttonStyle(.borderless)
                            .menuStyle(.button)
                        }

                        // The scroll area spans the page, so its bar rides the window's edge (or
                        // the week column's hairline) instead of the rows; the column sits inside.
                        ScrollView {
                            Group {
                                if !hasEntries {
                                    VStack(alignment: .leading, spacing: Look.Space.x16) {
                                        empty
                                        if let tip, place == .empty { tipView(tip, place: .empty) }
                                    }
                                } else {
                                    rows(matches, scroll: scroll, tip: place == .afterFirstDay ? tip : nil)
                                }
                            }
                            .frame(maxWidth: Look.pageWidth, alignment: .leading)
                            .padding(.top, Look.Space.x8)
                            .padding(.bottom, Look.Space.x24)
                            .padding(.horizontal, inset)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .id("top")
                        }
                        .scrollPosition($position)
                        .onAppear { if state.offset > 0 { position.scrollTo(y: state.offset) } }
                        .onScrollGeometryChange(for: CGFloat.self) {
                            max(0, $0.contentOffset.y)
                        } action: { _, y in
                            state.offset = y
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if wide {
                        // Beside the history, behind a hairline, like an inspector.
                        VerticalHairline().padding(.top, Look.titleRow)
                        HomeInsightColumn(insights: insights, totals: model.totals, openInsights: openInsights) {
                            if let tip, place == .column { tipView(tip, place: .column) }
                        }
                        .padding(.top, Look.pageBand - Look.Space.x2)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            .onChange(of: app?.id) {
                if app == nil { state.filteredAppID = nil }
                state.selected = nil
                scroll.scrollTo("top", anchor: .top)
            }
        }
        .sheet(item: $polishEntry) { entry in
            ClaudePolishSheet(model: model, entry: entry)
        }
        .toolbar { ToolbarSteady() }
        .foregroundStyle(Look.ink)
        // Dictionary is a page of this window: coming back here reads the file again.
        .task { hasOwnWords = !AppDefaults.dictionary.words.load().entries.isEmpty }
        .task(id: copyRevision) {
            guard state.copied != nil else { return }
            do { try await Task.sleep(for: .seconds(1.5)) } catch { return }
            state.copied = nil
        }
        .onDisappear { state.copied = nil }
        .onChange(of: model.recent.recovery, initial: true) { _, recovery in
            showingHistoryRecovery = recovery != nil
        }
        .alert("Morse couldn’t read all of your history", isPresented: $showingHistoryRecovery) {
            Button("OK") {}
        } message: {
            if model.recent.recovery == .unreadable {
                Text(
                    "Your history file is untouched. New entries stay in memory until you quit. To start saving again, use History options to clear all Morse history."
                )
            } else {
                Text(
                    "Morse recovered the entries it could read. Only those entries will be kept when history is saved.")
            }
        }
        .onChange(of: model.history.updateFailures, initial: true) { _, failures in
            showingHistoryFailure = failures > 0
        }
        .alert("Morse couldn’t update local history", isPresented: $showingHistoryFailure) {
            Button("Retry") { model.history.retry() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Recent changes may be missing or old entries may still be on this Mac.")
        }
        #if DEBUG
            .task {
                if let id = model.snapshotHomeAppID {
                    state.filteredAppID = id
                    return
                }
                let entries = model.recent.entries.filter(scope.includes)
                if let pick = model.snapshotHomeSelection, entries.indices.contains(pick) {
                    state.selected = entries[pick].id
                }
            }
        #endif
    }

    private func openInsights() {
        AppDefaults.shared.set(MainView.Page.insights.rawValue, forKey: MainWindow.pageKey)
    }

    private func copy(_ entry: RecentDictations.Entry) {
        let written = Inserter.copy(entry.historyCopyText)
        state.copied = written ? entry.id : nil
        copyRevision += 1
    }

    private func tipView(_ tip: HomeTip, place: HomeTips.Place) -> some View {
        HomeTipView(tip: tip, place: place) {
            closedTips = HomeTips.save(closing: tip, in: closedTips)
        }
    }

    /// Do not teach dictation while the feature is turned off.
    private var tips: HomeTips {
        guard model.dictationEnabled else {
            return HomeTips(closed: Set(HomeTip.allCases.map(\.rawValue)), hasOwnWords: true)
        }
        return HomeTips(closed: HomeTips.closed(from: closedTips), hasOwnWords: hasOwnWords)
    }

    private func appFilter(_ apps: [HistorySearch.App], selected: HistorySearch.App?, compact: Bool) -> some View {
        // "" stands for All apps: a bundle ID is never empty.
        let rows = [PickList.Row.choice(id: "", name: "All apps")] + apps.map { .choice(id: $0.id, name: $0.name) }
        return PaperPicker(
            title: "Filter by app", rows: rows, current: selected?.id ?? "",
            faces: { .app(bundleID: $0.id.isEmpty ? nil : $0.id) },
            search: PaperSearch(prompt: "Search apps", noun: "apps"), edge: .trailing
        ) { pick in
            if case .choice(let id) = pick { state.filteredAppID = id.isEmpty ? nil : id }
        } label: { open in
            PaperTrigger(open: open) {
                if compact && selected == nil {
                    Label("Filter by app", systemImage: "line.3.horizontal.decrease.circle").labelStyle(.iconOnly)
                } else {
                    HStack(spacing: Look.Space.x6) {
                        if let selected { AppIcon(bundleID: selected.id) }
                        Text(selected?.name ?? "All apps")
                            .font(Look.bodyMedium).lineLimit(1).truncationMode(.middle)
                        Image(systemName: "chevron.down").font(Look.caption).foregroundStyle(Look.quiet)
                    }
                    .foregroundStyle(Look.ink)
                    .fixedSize(horizontal: selected == nil, vertical: true)
                }
            }
        }
        .accessibilityLabel("Filter by app")
        .accessibilityValue(selected?.name ?? "All apps")
        .help(selected.map { "Filter by app: \($0.name)" } ?? "Filter by app")
    }

    private var historyControls: some View {
        // A private chat can hide saved chats. Counts and remembered facts can outlive every row.
        let rows: [PickList.Row] = [
            .choice(id: "keep", name: "Keep history on this Mac"),
            .action(id: "clear", name: "Clear all Morse history…"),
        ]
        return PaperPicker(
            title: "History options", rows: rows, current: model.keepHistory ? "keep" : nil, edge: .trailing
        ) { pick in
            switch pick {
            case .choice: if model.keepHistory { confirmingStopKeeping = true } else { model.keepHistory = true }
            case .action: confirmingClear = true
            }
        } label: { open in
            PaperTrigger(open: open) {
                Label("History options", systemImage: "ellipsis")
                    .labelStyle(.iconOnly)
                    .foregroundStyle(Look.ink)
                    .frame(minWidth: Look.hitTarget, minHeight: Look.Row.compact)
            }
        }
        .accessibilityLabel("History options")
        .confirmationDialog(
            "Stop keeping history?", isPresented: $confirmingStopKeeping, titleVisibility: .visible
        ) {
            Button("Stop keeping history", role: .destructive) { model.keepHistory = false }
        } message: {
            Text(
                "Saved dictations and chats are deleted, with everything Morse remembers about you. What’s here now stays until you quit Morse."
            )
        }
        .help("History options")
        .confirmationDialog(
            "Clear Morse history?", isPresented: $confirmingClear, titleVisibility: .visible
        ) {
            Button("Clear all history", role: .destructive) {
                state.selected = nil
                state.filteredAppID = nil
                state.copied = nil
                model.clearHistory()
            }
        } message: {
            Text(
                "This permanently deletes all dictations and chats in Morse, including hidden entries, and everything it remembers about you. Your provider’s own history stays separate."
            )
        }
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: Look.Space.x8) {
            Text("Your dictations from every app will appear here.")
        }
        .font(Look.body)
        .foregroundStyle(Look.windowHint)
        .fixedSize(horizontal: false, vertical: true)
    }

    /// Lazy: a week of history is hundreds of rows, and building them all made every
    /// page switch and row click wait (850 ms on a 290-entry history).
    private func rows(_ matches: HistorySearch, scroll: ScrollViewProxy, tip: HomeTip?) -> some View {
        LazyVStack(alignment: .leading, spacing: Look.Space.x2) {
            ForEach(matches.days) { day in
                SectionLabel(dayHeading(day.id))
                    .padding(.top, day.id == matches.days.first?.id ? 0 : Look.Space.x16)
                    .padding(.bottom, Look.Space.x4)
                ForEach(day.entries) { entry in
                    HistoryRow(
                        entry: entry, selected: entry.id == state.selected, keyboardFocus: focus == .results,
                        copied: state.copied == entry.id, copy: { copy(entry) },
                        polish: entry.isAssistant || model.providers.claudePolishModel == nil
                            ? nil : { polishEntry = entry }
                    )
                    .id(entry.id)
                    .onTapGesture {
                        if state.selected != entry.id { ClickTiming.start("row") }
                        state.selected = entry.id
                        focus = .results
                    }
                    .contextMenu {
                        Button("Copy dictation") { copy(entry) }
                        if !entry.isAssistant, model.providers.claudePolishModel != nil {
                            Button("Polish with Claude…") { polishEntry = entry }
                        }
                    }
                }
                // Without the side column, the tip waits after the first day, never above it.
                if let tip, day.id == matches.days.first?.id {
                    tipView(tip, place: .afterFirstDay)
                }
            }
        }
        .focusable()
        .focused($focus, equals: .results)
        .focusEffectDisabled()
        .onKeyPress(keys: [.upArrow, .downArrow]) { key in
            guard focus == .results else { return .ignored }
            move(key.key == .upArrow ? .up : .down, in: matches, scroll: scroll, from: state.selected)
            return .handled
        }
        .onKeyPress(.return) {
            guard focus == .results, let entry = matches.entry(for: state.selected) else { return .ignored }
            copy(entry)
            return .handled
        }
    }

    private func dayHeading(_ day: Date) -> Text {
        if calendar.isDateInToday(day) { return Text("Today") }
        if calendar.isDateInYesterday(day) { return Text("Yesterday") }
        return Text(day, format: .dateTime.weekday(.wide).month().day())
    }

    private func move(
        _ direction: HistorySearch.Direction, in matches: HistorySearch, scroll: ScrollViewProxy,
        from current: RecentDictations.Entry.ID?
    ) {
        guard let entry = matches.move(direction, from: current) else { return }
        state.selected = entry.id
        focus = .results
        scroll.scrollTo(entry.id)
    }
}
