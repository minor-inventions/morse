import MorseCore
import MorseInsert
import SwiftUI

/// The main window owns these positions across visits to Settings. A hidden history
/// should never keep handling keyboard commands or present its own sheets.
@MainActor @Observable final class HistoryPage {
    var filteredAppID: String?
    var selected: RecentDictations.Entry.ID?
    var copied: RecentDictations.Entry.ID?
    var previewing: RecentDictations.Entry.ID?
    var offset: CGFloat = 0
}

/// Two views of one local history. Retention and clearing apply to both.
struct HomeView: View {
    @Bindable var model: AppModel
    let scope: HistorySearch.Scope
    @Bindable var state: HistoryPage
    @State private var position = ScrollPosition()
    var openAssistantSettings: (() -> Void)?
    var openShortcuts: (() -> Void)?
    private var filteredAppID: String? {
        get { state.filteredAppID }
        nonmutating set { state.filteredAppID = newValue }
    }
    private var selected: RecentDictations.Entry.ID? {
        get { state.selected }
        nonmutating set { state.selected = newValue }
    }
    @State private var copyRevision = 0
    @State private var showingClearFailure = false
    @State private var confirmingClear = false
    private var previewing: RecentDictations.Entry.ID? {
        get { state.previewing }
        nonmutating set { state.previewing = newValue }
    }
    @State private var hasOwnWords = true
    @AppStorage(HomeTips.closedKey, store: AppDefaults.shared) private var closedTips = ""
    @AppStorage(HomeTips.askedKey, store: AppDefaults.shared) private var askedOnce = false
    @FocusState private var focus: Focus?
    @Environment(\.calendar) private var calendar

    private enum Focus { case results }

    var body: some View {
        let hasEntries = model.recent.entries.contains(where: scope.includes)
        let apps = scope == .dictations ? HistorySearch.apps(in: model.recent) : []
        let app = apps.first { $0.id == filteredAppID }
        return ScrollViewReader { scroll in
            GeometryReader { space in
                let inset = Look.inset(for: space.size.width)
                let matches = HistorySearch(
                    model.recent, query: "", scope: scope, bundleID: app?.id, calendar: calendar)
                // History's own numbers beside it, when the page is wide enough for both.
                let wide =
                    hasEntries && scope == .dictations
                    && space.size.width - 2 * inset - Look.panelWidth >= HomeColumn.minPageWidth
                let week = wide ? WeekSummary(model.recent.entries, calendar: calendar) : nil
                let tip = tips.tip
                let place = HomeTips.place(
                    hasEntries: hasEntries, columnShown: wide, searching: app != nil)
                HStack(alignment: .top, spacing: 0) {
                    VStack(alignment: .leading, spacing: 0) {
                        if scope == .dictations {
                            HomeHeader(model: model)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.bottom, Look.Space.x16)
                        }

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
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, Look.Space.x8)
                            .padding(.bottom, Look.Space.x24)
                            .id("top")
                        }
                        .scrollPosition($position)
                        .onAppear { if state.offset > 0 { position.scrollTo(y: state.offset) } }
                        .onScrollGeometryChange(for: CGFloat.self) {
                            max(0, $0.contentOffset.y)
                        } action: { _, y in
                            state.offset = y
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
                .overlay(alignment: .topLeading) {
                    PageBar(title: scope == .dictations ? "Home" : "Assistant", leading: inset) {
                        if !apps.isEmpty { appFilter(apps, selected: app) }
                        if let openAssistantSettings {
                            Button("Assistant settings", systemImage: "gearshape", action: openAssistantSettings)
                                .help("Assistant settings")
                        }
                        historyControls
                    }
                }
            }
            .onChange(of: app?.id) {
                if app == nil { filteredAppID = nil }
                selected = nil
                scroll.scrollTo("top", anchor: .top)
            }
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
        .onChange(of: model.historyClearFailures) { _, failures in
            showingClearFailure = failures > 0
        }
        .alert("Morse couldn’t clear the history files", isPresented: $showingClearFailure) {
            Button("Retry") { model.clearHistoryFile() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Some history or turn timings may still be on this Mac.")
        }
        .onChange(of: selected) { previewing = nil }
        #if DEBUG
            .task {
                if scope == .dictations, let id = model.snapshotHomeAppID {
                    filteredAppID = id
                    return
                }
                let entries = model.recent.entries.filter(scope.includes)
                if let pick = model.snapshotHomeSelection, entries.indices.contains(pick) {
                    selected = entries[pick].id
                }
            }
        #endif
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

    /// What Home teaches now (HomeTips): nothing on the Assistant page.
    private var tips: HomeTips {
        guard scope == .dictations else {
            return HomeTips(
                closed: Set(HomeTip.allCases.map(\.rawValue)), hasOwnWords: true, hasAsked: true, canAsk: false)
        }
        let asked = askedOnce || model.recent.entries.contains { $0.answer != nil }
        return HomeTips(
            closed: HomeTips.closed(from: closedTips), hasOwnWords: hasOwnWords, hasAsked: asked,
            canAsk: askShortcut != nil && !model.assistant.spokenQuestionsOnly)
    }

    /// "Tap ⌥⇧Space": how to ask, or nil when Morse can't be asked.
    private var askShortcut: (verb: String, key: String)? {
        guard model.assistant.isOn else { return nil }
        return HomeHeader.use(model.heardAskKeys, tapFirst: true)
    }

    private func appFilter(_ apps: [HistorySearch.App], selected: HistorySearch.App?) -> some View {
        Menu {
            Picker("Filter by app", selection: $state.filteredAppID) {
                Text("All apps").tag(String?.none)
                ForEach(apps) { app in Text(app.name).tag(Optional(app.id)) }
            }
            .pickerStyle(.inline)
        } label: {
            if let selected {
                Label(selected.name, systemImage: "line.3.horizontal.decrease.circle.fill")
                    .labelStyle(.titleAndIcon)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: Look.sidebarWidth, alignment: .leading)
            } else {
                Label("Filter by app", systemImage: "line.3.horizontal.decrease.circle")
            }
        }
        .menuIndicator(.hidden)
        .help(selected.map { "Filter by app: \($0.name)" } ?? "Filter by app")
    }

    private var historyControls: some View {
        Menu {
            Toggle("Keep both histories for 7 days", isOn: $model.keepHistory)
            Text(model.keepHistory ? "Turning off deletes saved history." : "New entries stay until you quit.")
            Divider()
            Button("Clear all Morse history…") { confirmingClear = true }
                .disabled(model.recent.entries.isEmpty && model.historyClearFailures == 0)
        } label: {
            Label("History options", systemImage: "ellipsis.circle")
        }
        .menuIndicator(.hidden)
        .help("History options")
        .confirmationDialog(
            "Clear Home and Assistant history?", isPresented: $confirmingClear, titleVisibility: .visible
        ) {
            Button("Clear all history", role: .destructive) {
                selected = nil
                filteredAppID = nil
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
            if scope == .questions {
                if let askShortcut {
                    ShortcutPrompt(shortcut: askShortcut, ending: "and ask.")
                    Text("Your questions and answers will appear here.")
                } else if let openAssistantSettings {
                    Text(model.assistant.isOn ? "Set an Ask shortcut." : "The assistant is off.")
                        .font(Look.pageTitle)
                        .foregroundStyle(Look.ink)
                        .accessibilityAddTraits(.isHeader)
                    if model.assistant.isOn, let openShortcuts {
                        Button("Open Shortcuts…", action: openShortcuts).settingsLink()
                    } else {
                        Button("Choose an assistant model…", action: openAssistantSettings).settingsLink()
                    }
                }
            } else {
                Text("Your dictations from every app will appear here.")
            }
        }
        .font(Look.body)
        .foregroundStyle(Look.windowHint)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: 420, alignment: .leading)
    }

    /// Lazy: a week of history is hundreds of rows, and building them all made every
    /// page switch and row click wait (850 ms on a 290-entry history).
    private func rows(_ matches: HistorySearch, scroll: ScrollViewProxy, tip: HomeTip?) -> some View {
        LazyVStack(alignment: .leading, spacing: 2) {
            ForEach(matches.days) { day in
                SectionLabel(dayHeading(day.id))
                    .padding(.top, day.id == matches.days.first?.id ? 0 : Look.Space.x16)
                    .padding(.bottom, Look.Space.x4)
                ForEach(day.entries) { entry in
                    HistoryRow(
                        entry: entry, selected: entry.id == selected, keyboardFocus: focus == .results,
                        copied: state.copied == entry.id, copy: { copy(entry) },
                        copyQuestion: { copy(entry, question: true) },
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
                        Button(entry.copyLabel) { copy(entry) }
                        if entry.hasCopyableAnswer {
                            Button("Copy question") { copy(entry, question: true) }
                        }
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
        selected = entry.id
        focus = .results
        scroll.scrollTo(entry.id)
    }
}
