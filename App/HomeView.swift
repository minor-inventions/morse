import MorseCore
import MorseInsert
import SwiftUI

/// Two views of one local history. Retention and clearing apply to both.
struct HomeView: View {
    @Bindable var model: AppModel
    let scope: HistorySearch.Scope
    var openAssistantSettings: (() -> Void)?
    /// The app filter, shown as a token in the search field.
    @State private var appTokens: [HistorySearch.App] = []
    @State private var selected: RecentDictations.Entry.ID?
    @State private var confirmingClear = false
    @State private var query = ""
    @State private var previewing: RecentDictations.Entry.ID?
    @State private var hasOwnWords = true
    @AppStorage(HomeTips.closedKey, store: AppDefaults.shared) private var closedTips = ""
    @AppStorage(HomeTips.askedKey, store: AppDefaults.shared) private var askedOnce = false
    @FocusState private var focus: Focus?
    @FocusState private var searching: Bool
    /// Returns pressed in the search field.
    @State private var submits = 0
    @Environment(\.calendar) private var calendar

    private enum Focus { case results }

    var body: some View {
        let hasEntries = model.recent.entries.contains(where: scope.includes)
        let apps = scope == .dictations ? HistorySearch.apps(in: model.recent) : []
        let app = apps.first { $0.id == appTokens.last?.id }
        return ScrollViewReader { scroll in
            GeometryReader { space in
                let inset = Look.inset(for: space.size.width)
                let matches = HistorySearch(
                    model.recent, query: query, scope: scope, bundleID: app?.id, calendar: calendar)
                // History's own numbers beside it, when the page is wide enough for both.
                let wide =
                    scope == .dictations && space.size.width - 2 * inset - Look.panelWidth >= HomeColumn.minPageWidth
                let week = wide ? WeekSummary(model.recent.entries, calendar: calendar) : nil
                let tip = tips.tip
                let place = HomeTips.place(
                    hasEntries: hasEntries, columnShown: wide, searching: !query.isEmpty || app != nil)
                HStack(alignment: .top, spacing: 0) {
                    VStack(alignment: .leading, spacing: 0) {
                        if scope == .dictations {
                            HomeHeader(model: model)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.bottom, Look.Space.x12)
                        }

                        ScrollView {
                            Group {
                                if !hasEntries {
                                    VStack(alignment: .leading, spacing: Look.Space.x16) {
                                        empty
                                        if let tip, place == .empty { tipView(tip, place: .empty) }
                                    }
                                } else if matches.days.isEmpty {
                                    Text("No matches").foregroundStyle(Look.quiet)
                                } else {
                                    rows(matches, scroll: scroll, tip: place == .afterFirstDay ? tip : nil)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, 8)
                            .padding(.bottom, 24)
                            .id("top")
                        }
                        .contentMargins(.horizontal, 12, for: .scrollContent)
                        .padding(.horizontal, -12)
                    }
                    .frame(maxWidth: Look.pageWidth, alignment: .leading)
                    .padding(.top, Look.titleRow + Look.Space.x8)
                    .padding(.horizontal, inset)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if wide {
                        // Beside the history, behind a hairline, like an inspector.
                        VerticalHairline().padding(.top, Look.titleRow)
                        HomeWeek(summary: week) {
                            if let tip, place == .column { tipView(tip, place: .column) }
                        }
                        .padding(.horizontal, Look.Space.x20)
                        .padding(.top, Look.titleRow + Look.Space.x12)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .onChange(of: submits) {
                    // Return in the search field: the first match, ready to copy or move from.
                    move(.down, in: matches, scroll: scroll, from: nil)
                }
            }
            .onChange(of: app?.id) {
                if app == nil, !appTokens.isEmpty { appTokens = [] }
                selected = nil
                scroll.scrollTo("top", anchor: .top)
            }
            .background {
                // ⌘F: the toolbar's search field. Morse has no Find menu command to give it one, so a
                // zero-size button carries the shortcut.
                Button("Find") {
                    scroll.scrollTo("top", anchor: .top)
                    searching = true
                }
                .keyboardShortcut("f")
                .opacity(0)
                .frame(width: 0, height: 0)
                .accessibilityHidden(true)
            }
        }
        .overlay(alignment: .topLeading) {
            PageBar(title: scope == .dictations ? "Home" : "Assistant") {
                if !apps.isEmpty { appFilter(apps) }
                if let openAssistantSettings {
                    Button("Assistant settings", systemImage: "gearshape", action: openAssistantSettings)
                        .help("Assistant settings")
                }
                historyControls
            }
        }
        .toolbar {
            // Alone in the toolbar, search would sit at its leading edge, over the page's name.
            if #available(macOS 26, *) { ToolbarSpacer(.flexible) }
        }
        .searchable(
            text: $query, tokens: $appTokens, placement: .toolbar,
            prompt: Text(scope == .dictations ? "Search by words or app" : "Search questions")
        ) { token in
            Label(token.name, systemImage: "app")
        }
        .searchFocused($searching)
        // Above .searchable, or the toolbar field never sees it; the page acts on the count.
        .onSubmit(of: .search) { submits += 1 }
        .background(Look.surface)
        .foregroundStyle(Look.ink)
        .onChange(of: query) { selected = nil }
        // Dictionary is a page of this window: coming back here reads the file again.
        .task { hasOwnWords = !AppDefaults.words.load().entries.isEmpty }
        .onChange(of: selected) { previewing = nil }
        #if DEBUG
            .task {
                let entries = model.recent.entries.filter(scope.includes)
                if let pick = model.snapshotHomeSelection, entries.indices.contains(pick) {
                    selected = entries[pick].id
                }
            }
        #endif
    }

    private func tipView(_ tip: HomeTip, place: HomeTips.Place) -> some View {
        HomeTipView(tip: tip, place: place, askKey: askKey) {
            closedTips = HomeTips.save(closing: tip, in: closedTips)
        }
    }

    /// What Home teaches now (HomeTips): nothing on the Assistant page.
    private var tips: HomeTips {
        guard scope == .dictations else {
            return HomeTips(
                closed: Set(HomeTip.allCases.map(\.rawValue)), hasOwnWords: true, hasAsked: true, canAsk: false)
        }
        let asked = askedOnce || model.recent.entries.contains { $0.answer != nil }
        return HomeTips(
            closed: HomeTips.closed(from: closedTips), hasOwnWords: hasOwnWords, hasAsked: asked,
            canAsk: askKey != nil)
    }

    /// "Tap ⌥⇧Space": how to ask, or nil when Morse can't be asked.
    private var askKey: String? {
        guard model.assistant.isOn else { return nil }
        return HomeHeader.use(model.heardAskKeys, tapFirst: true).map { "\($0.verb) \($0.key)" }
    }

    private func appFilter(_ apps: [HistorySearch.App]) -> some View {
        let picked = Binding<String?>(
            get: { appTokens.last?.id },
            set: { id in appTokens = apps.filter { $0.id == id } })
        return Menu {
            Picker("Filter by app", selection: picked) {
                Text("All apps").tag(String?.none)
                ForEach(apps) { app in Text(app.name).tag(Optional(app.id)) }
            }
            .pickerStyle(.inline)
        } label: {
            Label(
                "Filter by app",
                systemImage: appTokens.isEmpty
                    ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
        }
        .menuIndicator(.hidden)
        .help("Filter by app")
    }

    private var historyControls: some View {
        Menu {
            Toggle("Keep the last 7 days on this Mac", isOn: $model.keepHistory)
            Divider()
            Button("Clear History…") { confirmingClear = true }
                .disabled(model.recent.entries.isEmpty)
        } label: {
            Label("History options", systemImage: "ellipsis.circle")
        }
        .menuIndicator(.hidden)
        .help("History options")
        .confirmationDialog("Clear your history?", isPresented: $confirmingClear) {
            Button("Clear History", role: .destructive) {
                selected = nil
                query = ""
                appTokens = []
                model.clearHistory()
            }
        } message: {
            Text(
                "This permanently deletes all dictations, questions and answers in Morse, including hidden entries. Your provider’s own history stays separate."
            )
        }
    }

    private var empty: some View {
        Group {
            if scope == .questions {
                if model.assistant.isOn {
                    Text("No questions yet. Your questions and answers will appear here.")
                } else if let openAssistantSettings {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("The assistant is off.")
                        Button("Assistant settings…", action: openAssistantSettings)
                    }
                }
            } else {
                Text("Nothing yet. What you say in any app shows up here.")
            }
        }
        .font(Look.reading)
        .lineSpacing(Look.readingLeading)
        .foregroundStyle(Look.quiet)
        .frame(maxWidth: 420, alignment: .leading)
    }

    /// Lazy: a week of history is hundreds of rows, and building them all made every
    /// page switch and row click wait (850 ms on a 290-entry history).
    private func rows(_ matches: HistorySearch, scroll: ScrollViewProxy, tip: HomeTip?) -> some View {
        LazyVStack(alignment: .leading, spacing: 2) {
            ForEach(matches.days) { day in
                SectionLabel(dayHeading(day.id))
                    .padding(.top, day.id == matches.days.first?.id ? 0 : Look.Space.x16)
                    .padding(.bottom, 2)
                ForEach(day.entries) { entry in
                    HistoryRow(
                        entry: entry, selected: entry.id == selected, keyboardFocus: focus == .results,
                        copy: { Inserter.copy(entry.text) },
                        makeBrief: {
                            focus = nil
                            if let answer = entry.answer {
                                model.openCodingReview(entry.text + "\n\n" + answer)
                            } else {
                                previewing = entry.id
                            }
                        }
                    )
                    .id(entry.id)
                    .onTapGesture {
                        if selected != entry.id { ClickTiming.start("row") }
                        selected = entry.id
                        focus = .results
                    }
                    .contextMenu {
                        Button("Copy") { Inserter.copy(entry.text) }
                        if let answer = entry.answer {
                            Button("Review coding task…") { model.openCodingReview(entry.text + "\n\n" + answer) }
                        }
                    }
                    if previewing == entry.id, selected == entry.id {
                        BriefPreview(entry: entry, review: model.openCodingReview) {
                            previewing = nil
                            focus = .results
                        }
                        .id("brief")
                        .onAppear { scroll.scrollTo("brief", anchor: .center) }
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
            move(key.key == .upArrow ? .up : .down, in: matches, scroll: scroll, from: selected)
            return .handled
        }
        .onKeyPress(.return) {
            guard focus == .results, let entry = matches.entry(for: selected) else { return .ignored }
            Inserter.copy(entry.text)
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
        selected = entry.id
        focus = .results
        scroll.scrollTo(entry.id)
    }
}
