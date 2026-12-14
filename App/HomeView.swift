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
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: space.size.width < 340 ? 5 : 10) {
                        PageTitle(title: scope == .dictations ? "History" : "Assistant")
                            .layoutPriority(1)
                        Spacer(minLength: 0)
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
                    .padding(.top, Look.headerTop)
                    .padding(.bottom, 12)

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
            } else if let key = model.holdKey {
                Text(
                    "Nothing yet. Hold \(Text(key).fontWeight(.semibold).foregroundStyle(Look.ink)) in any app and talk. What you say shows up here too."
                )
            } else {
                Text("Nothing yet. Set a dictation key in Settings → Keys, then talk in any app.")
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
                    Row(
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

/// One dictation: when, what you said, and where it went.
private struct Row: View {
    let entry: RecentDictations.Entry
    let selected: Bool
    let keyboardFocus: Bool
    let copy: () -> Void
    let makeBrief: () -> Void

    @State private var hovered = false
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            transcript(entry.text)
            if let answer = entry.answer {
                transcript(answer).foregroundStyle(Look.quiet)
            }
            HStack(spacing: 6) {
                Text(entry.app.isEmpty ? "Unknown app" : entry.app)
                    .fontWeight(.medium)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text("·").accessibilityHidden(true)
                Text(entry.date, format: .dateTime.hour().minute())
                    .monospacedDigit()
                    .fixedSize()
                Spacer(minLength: 0)
                if selected {
                    if entry.answer == nil {
                        Button(action: makeBrief) { actionLabel("Make Brief…", symbol: "square.and.pencil") }
                            .help("Make Brief…")
                    } else {
                        Button("Review coding task…", action: makeBrief)
                    }
                }
                Button(action: copy) {
                    actionLabel("Copy", symbol: "doc.on.doc")
                }
                .help("Copy (⌘C)")
                .keyboardShortcut(selected && keyboardFocus ? KeyboardShortcut("c", modifiers: .command) : nil)
                .opacity(selected || hovered ? 1 : 0)
                .disabled(!selected && !hovered)
                .accessibilityHidden(!selected)
            }
            .buttonStyle(.borderless)
            .tint(Look.quiet)
            .font(.callout)
            .foregroundStyle(Look.quiet)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(selected ? Look.ink.opacity(0.09) : hovered ? Look.hover : .clear, in: .rect(cornerRadius: 7))
        .overlay {
            if selected && contrast == .increased {
                RoundedRectangle(cornerRadius: 7)
                    .strokeBorder(Look.quiet, lineWidth: 1)
                    .allowsHitTesting(false)
            }
        }
        .padding(.horizontal, -12)
        .contentShape(.rect)
        .onHover { hovered = $0 }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityActions {
            Button("Copy", action: copy)
            if selected { Button(entry.answer == nil ? "Make Brief…" : "Review coding task…", action: makeBrief) }
        }
    }

    private func actionLabel(_ title: LocalizedStringKey, symbol: String) -> some View {
        Label(title, systemImage: symbol)
            .labelStyle(.iconOnly)
            .font(.system(size: 14))
            .frame(width: 26, height: 26)
            .contentShape(.rect)
    }

    private func transcript(_ text: String) -> some View {
        Text(text)
            .font(Look.reading)
            .lineSpacing(Look.readingLeading)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
    }
}
