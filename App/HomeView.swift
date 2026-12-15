import MorseCore
import MorseInsert
import SwiftUI

/// Two views of one local history. Retention and clearing apply to both.
struct HomeView: View {
    @Bindable var model: AppModel
    let scope: HistorySearch.Scope
    var openAssistantSettings: (() -> Void)?
    @State private var appID: String?
    @State private var selected: RecentDictations.Entry.ID?
    @State private var confirmingClear = false
    @State private var query = ""
    @State private var previewing: RecentDictations.Entry.ID?
    @State private var hasOwnWords = true
    @AppStorage(HomeTips.closedKey, store: AppDefaults.shared) private var closedTips = ""
    @AppStorage(HomeTips.askedKey, store: AppDefaults.shared) private var askedOnce = false
    @FocusState private var focus: Focus?
    @Environment(\.calendar) private var calendar

    private enum Focus { case search, results }

    var body: some View {
        let hasEntries = model.recent.entries.contains(where: scope.includes)
        let apps = scope == .dictations ? HistorySearch.apps(in: model.recent) : []
        let app = apps.first { $0.id == appID }
        return ScrollViewReader { scroll in
            GeometryReader { space in
                let inset = Look.inset(for: space.size.width)
                let matches = HistorySearch(
                    model.recent, query: query, scope: scope, bundleID: app?.id, calendar: calendar)
                // History's own numbers beside it, when the page is wide enough for both.
                let wide = scope == .dictations && space.size.width - 2 * inset >= HomeWeek.minPageWidth
                let week = wide ? WeekSummary(model.recent.entries, calendar: calendar) : nil
                let tips = tips
                HStack(alignment: .top, spacing: 28) {
                    VStack(alignment: .leading, spacing: 0) {
                        // Home's top line takes the full width, with the controls on a row of
                        // their own under it; Assistant keeps them beside its title.
                        let header =
                            scope == .dictations
                            ? AnyLayout(VStackLayout(alignment: .trailing, spacing: 14))
                            : AnyLayout(HStackLayout(alignment: .top, spacing: space.size.width < 340 ? 5 : 10))
                        header {
                            Group {
                                if scope == .dictations {
                                    HomeHeader(model: model, tip: tips.tip) {
                                        closedTips = HomeTips.save(closing: .projectNames, in: closedTips)
                                    }
                                } else {
                                    PageTitle(title: "Assistant")
                                }
                            }
                            .layoutPriority(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            HStack(spacing: space.size.width < 340 ? 5 : 10) {
                                if hasEntries {
                                    search(matches, scroll: scroll)
                                        .frame(minWidth: 108, maxWidth: 230)
                                }
                                if !apps.isEmpty { appFilter(apps) }
                                if let openAssistantSettings {
                                    Button(action: openAssistantSettings) {
                                        Label("Assistant settings", systemImage: "gearshape")
                                            .labelStyle(.iconOnly)
                                            .font(.system(size: 16))
                                            .frame(width: 26, height: 26)
                                            .contentShape(.rect)
                                    }
                                    .buttonStyle(.borderless)
                                    .tint(Look.quiet)
                                    .help("Assistant settings")
                                }
                                historyControls
                            }
                            .frame(height: Look.headerHeight)
                        }
                        .padding(.top, Look.headerTop)
                        .padding(.bottom, scope == .dictations ? 4 : 12)

                        if let app {
                            Button {
                                appID = nil
                            } label: {
                                Label(app.name, systemImage: "xmark.circle.fill").lineLimit(1)
                            }
                            .buttonStyle(.borderless)
                            .tint(Look.quiet)
                            .accessibilityLabel("Clear app filter for \(app.name)")
                            .help("Clear app filter")
                            .padding(.bottom, 6)
                        }

                        ScrollView {
                            Group {
                                if !hasEntries {
                                    empty
                                } else if matches.days.isEmpty {
                                    Text("No matches").foregroundStyle(Look.quiet)
                                } else {
                                    rows(matches, scroll: scroll)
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
                    if wide, week != nil || tips.tryThis != nil {
                        HomeWeek(summary: week, tryThis: tips.tryThis, askKey: askKey)
                            .padding(.top, Look.headerTop + 4)
                    }
                }
                .padding(.horizontal, inset)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            .onChange(of: app?.id) {
                if app == nil { appID = nil }
                selected = nil
                scroll.scrollTo("top", anchor: .top)
            }
        }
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

    /// What Home teaches now (HomeTips): nothing on the Assistant page.
    private var tips: HomeTips {
        guard scope == .dictations else {
            return HomeTips(closed: [HomeTip.projectNames.rawValue], hasOwnWords: true, hasAsked: true, canAsk: false)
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
        Menu {
            Picker("Filter by app", selection: $appID) {
                Text("All apps").tag(String?.none)
                ForEach(apps) { app in Text(app.name).tag(Optional(app.id)) }
            }
            .pickerStyle(.inline)
        } label: {
            Image(
                systemName: appID == nil
                    ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill"
            )
            .font(.system(size: 16))
            .frame(width: 24, height: 26)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .tint(Look.quiet)
        .fixedSize()
        .accessibilityLabel("Filter by app")
        .help("Filter by app")
    }

    private var historyControls: some View {
        Menu {
            Toggle("Keep the last 7 days on this Mac", isOn: $model.keepHistory)
            Divider()
            Button("Clear History…") { confirmingClear = true }
                .disabled(model.recent.entries.isEmpty)
        } label: {
            Image(systemName: "ellipsis.circle")
                .font(.system(size: 16))
                .frame(width: 24, height: 26)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .tint(Look.quiet)
        .fixedSize()
        .accessibilityLabel("History options")
        .help("History options")
        .confirmationDialog("Clear your history?", isPresented: $confirmingClear) {
            Button("Clear History", role: .destructive) {
                selected = nil
                query = ""
                appID = nil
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

    private func search(_ matches: HistorySearch, scroll: ScrollViewProxy) -> some View {
        HStack(spacing: 6) {
            Button("Find", systemImage: "magnifyingglass") {
                scroll.scrollTo("top", anchor: .top)
                focus = .search
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.plain)
            .keyboardShortcut("f")
            .help("Find (⌘F)")
            .foregroundStyle(Look.quiet)
            TextField("Search by words or app", text: $query, prompt: Text(""))
                .textFieldStyle(.plain)
                .fieldPrompt("Search", label: "Search by words or app", when: query.isEmpty)
                .font(.body)
                .autocorrectionDisabled()
                .focused($focus, equals: .search)
                .help("Press Return to select the first match, then use ↑ or ↓ to choose and ⌘C to copy.")
                .onSubmit { move(.down, in: matches, scroll: scroll, from: nil) }
                .onKeyPress(.downArrow) {
                    move(.down, in: matches, scroll: scroll, from: nil)
                    return .handled
                }
                .onExitCommand { query = "" }
            if !query.isEmpty {
                Button("Clear search", systemImage: "xmark.circle.fill") {
                    query = ""
                    focus = .search
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.plain)
                .foregroundStyle(Look.quiet)
            }
        }
        .padding(.horizontal, 9)
        .frame(minHeight: 28)
        .modifier(EditingSurface(focused: focus == .search, compact: true))
    }

    /// Lazy: a week of history is hundreds of rows, and building them all made every
    /// page switch and row click wait (850 ms on a 290-entry history).
    private func rows(_ matches: HistorySearch, scroll: ScrollViewProxy) -> some View {
        LazyVStack(alignment: .leading, spacing: 2) {
            ForEach(matches.days) { day in
                dayHeading(day.id)
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(Look.quiet)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.top, day.id == matches.days.first?.id ? 0 : 16)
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
