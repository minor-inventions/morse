import MorseCore
import MorseInsert
import SwiftUI

/// The main window owns these positions across visits to Settings. A hidden history
/// should never keep handling keyboard commands or present its own sheets.
@MainActor @Observable final class HistoryPage {
    var filteredAppID: String?
    var selected: RecentDictations.Entry.ID?
    var copied: RecentDictations.Entry.ID?
    var offset: CGFloat = 0
}

/// Two views of one local history. Retention and clearing apply to both.
struct HomeView: View {
    @Bindable var model: AppModel
    let scope: HistorySearch.Scope
    @Bindable var state: HistoryPage
    @State private var position = ScrollPosition()
    var openAssistantSettings: (() -> Void)?
    @State private var copyRevision = 0
    @State private var showingClearFailure = false
    @State private var confirmingClear = false
    @State private var confirmingStopKeeping = false
    @State private var hasOwnWords = true
    @AppStorage(HomeTips.closedKey, store: AppDefaults.shared) private var closedTips = ""
    @AppStorage(HomeTips.askedKey, store: AppDefaults.shared) private var askedOnce = false
    @FocusState private var focus: Focus?
    @Environment(\.calendar) private var calendar

    private enum Focus { case results }

    var body: some View {
        let hasEntries = model.recent.entries.contains(where: scope.includes)
        let apps = scope == .dictations ? HistorySearch.apps(in: model.recent) : []
        let app = apps.first { $0.id == state.filteredAppID }
        let page: MainView.Page = scope == .dictations ? .home : .questions
        return ScrollViewReader { scroll in
            GeometryReader { space in
                let inset = Look.inset(for: space.size.width)
                let matches = HistorySearch(
                    model.recent, query: "", scope: scope, bundleID: app?.id, calendar: calendar)
                // History's own numbers beside it, when the page is wide enough for both.
                let wide =
                    hasEntries && scope == .dictations
                    && space.size.width - 2 * inset - Look.panelWidth >= HomeColumn.minPageWidth
                let insights = wide ? InsightsSummary(model.totals, calendar: calendar) : nil
                let tip = tips.tip
                let place = HomeTips.place(
                    hasEntries: hasEntries, columnShown: wide, searching: app != nil)
                HStack(alignment: .top, spacing: 0) {
                    VStack(alignment: .leading, spacing: 0) {
                        let compact = inset == Look.formMargin
                        VStack(alignment: .leading, spacing: 0) {
                            PageBar(title: page.title, compact: compact) {
                                FeatureSwitch(model: model, page: page, openAssistant: openAssistantSettings)
                                Spacer(minLength: 0)
                                HStack(spacing: Look.Space.x8) {
                                    if !apps.isEmpty { appFilter(apps, selected: app, compact: compact) }
                                    if let openAssistantSettings {
                                        AssistantModelButton(
                                            model: model, compact: compact, open: openAssistantSettings)
                                    }
                                    historyControls
                                }
                                .buttonStyle(.borderless)
                                .menuStyle(.button)
                            }
                            HomeHeader(model: model, page: page, empty: !hasEntries)
                                .padding(.bottom, Look.Space.x16)
                        }
                        .frame(maxWidth: Look.pageWidth, alignment: .leading)
                        .padding(.horizontal, inset)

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
        .toolbar { ToolbarSteady() }
        .foregroundStyle(Look.ink)
        // Dictionary is a page of this window: coming back here reads the file again.
        .task { hasOwnWords = !AppDefaults.dictionary.words.load().entries.isEmpty }
        .task(id: model.assistant.pausedSelection) {
            guard scope == .questions, !AppDefaults.snapshotting, model.assistant.pausedSelection != nil else {
                return
            }
            await model.library.refresh()
        }
        .task(id: copyRevision) {
            guard state.copied != nil else { return }
            do { try await Task.sleep(for: .seconds(1.5)) } catch { return }
            state.copied = nil
        }
        .onDisappear { state.copied = nil }
        .onChange(of: model.historyClearFailures) { _, failures in
            showingClearFailure = failures > 0
        }
        .alert("Morse couldn’t clear the history files", isPresented: $showingClearFailure) {
            Button("Retry") { model.clearHistoryFile() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Some history may still be on this Mac.")
        }
        #if DEBUG
            .task {
                if scope == .dictations, let id = model.snapshotHomeAppID {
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

    private func copy(_ entry: RecentDictations.Entry, question: Bool = false) {
        let written = Inserter.copy(question ? entry.text : entry.historyCopyText)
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
        guard scope == .dictations, model.dictationEnabled else {
            return HomeTips(
                closed: Set(HomeTip.allCases.map(\.rawValue)), hasOwnWords: true, hasAsked: true, canAsk: false)
        }
        let asked = askedOnce || model.recent.entries.contains { $0.answer != nil }
        return HomeTips(
            closed: HomeTips.closed(from: closedTips), hasOwnWords: hasOwnWords, hasAsked: asked,
            canAsk: !model.heardAskKeys.active.isEmpty && !model.assistant.spokenQuestionsOnly)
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
        let canClear = !model.recent.entries.isEmpty || model.historyClearFailures > 0
        let rows =
            [PickList.Row.choice(id: "keep", name: "Keep both histories for 7 days")]
            + (canClear ? [.action(id: "clear", name: "Clear all Morse history…")] : [])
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
            Text("Saved history is deleted. What’s here now stays until you quit Morse.")
        }
        .help("History options")
        .confirmationDialog(
            "Clear Dictation and Assistant history?", isPresented: $confirmingClear, titleVisibility: .visible
        ) {
            Button("Clear all history", role: .destructive) {
                state.selected = nil
                state.filteredAppID = nil
                state.copied = nil
                model.clearHistory()
            }
        } message: {
            Text(
                "This permanently deletes all dictations, questions and answers in Morse, including hidden entries. Your provider’s own history stays separate."
            )
        }
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: Look.Space.x8) {
            if scope == .dictations {
                Text("Your dictations from every app will appear here.")
            } else if !model.assistant.isOn, model.assistant.pausedSelection == nil, let openAssistantSettings {
                Text("Choose a model to turn on Assistant.")
                Button("Choose a model…", action: openAssistantSettings).settingsLink()
            } else {
                Text("Your questions and answers will appear here.")
            }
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
                        copyQuestion: { copy(entry, question: true) }
                    )
                    .id(entry.id)
                    .onTapGesture {
                        if state.selected != entry.id { ClickTiming.start("row") }
                        state.selected = entry.id
                        focus = .results
                    }
                    .contextMenu {
                        Button(entry.copyLabel) { copy(entry) }
                        if entry.hasCopyableAnswer {
                            Button("Copy question") { copy(entry, question: true) }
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
