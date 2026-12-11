import MorseCore
import MorseInsert
import SwiftUI

/// Home in the Morse window: what you said in the last week, newest first, with the
/// history switch and Clear History kept at the foot of the window.
/// Select a row for its Copy button; right-click and ⌘C copy too.
struct HomeView: View {
    @Bindable var model: AppModel
    @State private var selected: RecentDictations.Entry.ID?
    @State private var confirmingClear = false
    @State private var query = ""
    @State private var previewing: RecentDictations.Entry.ID?
    @FocusState private var focus: Focus?
    @Environment(\.calendar) private var calendar

    private enum Focus { case search, results }

    private var entries: [RecentDictations.Entry] { model.recent.entries }

    var body: some View {
        ScrollViewReader { scroll in
            GeometryReader { space in
                let matches = HistorySearch(model.recent, query: query, calendar: calendar)
                VStack(alignment: .leading, spacing: 0) {
                    // Keep the same field, selection and focus when the sidebar is resized.
                    let width = space.size.width - 2 * Look.pageInset
                    let compact = width < 330
                    let layout =
                        compact
                        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                        : AnyLayout(HStackLayout(spacing: 16))
                    layout {
                        PageTitle(title: "History").fixedSize()
                        if !entries.isEmpty {
                            if !compact { Spacer(minLength: 0) }
                            search(matches, scroll: scroll)
                                .frame(maxWidth: 300)
                        }
                    }
                    .padding(.top, Look.pageTop)
                    .padding(.bottom, compact ? 8 : 16)

                    ScrollView {
                        Group {
                            if entries.isEmpty {
                                empty
                            } else if matches.days.isEmpty {
                                Text("No matches").foregroundStyle(Look.quiet)
                            } else {
                                rows(matches, scroll: scroll, stackActions: width < 280)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 8)
                        .padding(.bottom, 24)
                        .id("top")
                    }
                    .contentMargins(.horizontal, 12, for: .scrollContent)
                    .padding(.horizontal, -12)
                    historyControls.padding(.top, 8)
                }
                .frame(maxWidth: Look.pageWidth, alignment: .leading)
                .padding(.horizontal, Look.pageInset)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .background(Look.paper)
        .foregroundStyle(Look.ink)
        .onChange(of: query) { selected = nil }
        .onChange(of: selected) { previewing = nil }
        #if DEBUG
            .task { if let pick = model.snapshotHomeSelection { selected = entries[pick].id } }
        #endif
    }

    /// The switch and the button: nothing else about history is a setting.
    private var historyControls: some View {
        VStack(spacing: 12) {
            Hairline()
            HStack(spacing: 12) {
                Toggle("Keep the last 7 days on this Mac", isOn: $model.keepHistory)
                    .foregroundStyle(Look.quiet)
                Spacer(minLength: 0)
                Button("Clear History…") { confirmingClear = true }
                    .buttonStyle(.borderless)
                    .foregroundStyle(Look.quiet)
                    .fixedSize()
                    .disabled(entries.isEmpty)
            }
            .font(.callout)
        }
        .padding(.bottom, 16)
        .confirmationDialog("Clear your history?", isPresented: $confirmingClear) {
            Button("Clear History", role: .destructive) {
                selected = nil
                query = ""
                model.clearHistory()
            }
        } message: {
            Text(
                "This deletes all Morse history on this Mac, including entries hidden by search. This can't be undone.")
        }
    }

    private var empty: some View {
        Group {
            if let key = model.holdKey {
                Text(
                    "Nothing yet. Hold \(Text(key).fontWeight(.semibold).foregroundStyle(Look.ink)) in any app and talk. What you say shows up here too."
                )
            } else {
                Text("Nothing yet. Set a dictation key under Keys, then talk in any app.")
            }
        }
        .font(Look.reading)
        .lineSpacing(Look.readingLeading)
        .foregroundStyle(Look.quiet)
        .frame(maxWidth: 420, alignment: .leading)
    }

    private func search(_ matches: HistorySearch, scroll: ScrollViewProxy) -> some View {
        HStack(spacing: 8) {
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
                .fieldPrompt("Search by words or app", when: query.isEmpty)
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
        .padding(.horizontal, 12)
        .frame(minHeight: 34)
        .modifier(EditingSurface(focused: focus == .search))
    }

    private func rows(_ matches: HistorySearch, scroll: ScrollViewProxy, stackActions: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(matches.days) { day in
                HStack(spacing: 12) {
                    dayHeading(day.id)
                        .font(Look.section)
                        .fixedSize()
                        .accessibilityAddTraits(.isHeader)
                    Hairline()
                }
                .padding(.top, day.id == matches.days.first?.id ? 0 : 16)
                .padding(.bottom, 4)
                ForEach(day.entries) { entry in
                    Row(
                        entry: entry, selected: entry.id == selected, keyboardFocus: focus == .results,
                        stackActions: stackActions,
                        copy: { Inserter.copy(entry.text) },
                        makeBrief: {
                            focus = nil
                            previewing = entry.id
                        }
                    )
                    .id(entry.id)
                    .onTapGesture {
                        selected = entry.id
                        focus = .results
                    }
                    .contextMenu { Button("Copy") { Inserter.copy(entry.text) } }
                    if previewing == entry.id, selected == entry.id {
                        BriefPreview(entry: entry) {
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
    let stackActions: Bool
    let copy: () -> Void
    let makeBrief: () -> Void

    @State private var hovered = false
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            transcript(entry.text)
            if let answer = entry.answer {
                transcript(answer).foregroundStyle(Look.quiet)
            }
            let layout =
                stackActions && selected && entry.answer == nil
                ? AnyLayout(VStackLayout(alignment: .trailing, spacing: 8))
                : AnyLayout(HStackLayout(spacing: 8))
            layout {
                HStack(spacing: 8) {
                    Text(entry.app.isEmpty ? "Unknown app" : entry.app)
                        .fontWeight(.medium)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text("·").accessibilityHidden(true)
                    Text(entry.date, format: .dateTime.hour().minute())
                        .monospacedDigit()
                        .fixedSize()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: 8) {
                    if selected && entry.answer == nil {
                        Button("Make Brief…", action: makeBrief)
                    }
                    Button("Copy", action: copy)
                        .keyboardShortcut(selected && keyboardFocus ? KeyboardShortcut("c", modifiers: .command) : nil)
                        .opacity(selected || hovered ? 1 : 0)
                        .disabled(!selected && !hovered)
                        .accessibilityHidden(!selected)
                }
                .fixedSize()
            }
            .font(.callout)
            .foregroundStyle(Look.quiet)
            .controlSize(.regular)
            .frame(minHeight: 24)
        }
        .padding(12)
        .background(selected ? Look.paper2 : hovered ? Look.hover : .clear, in: .rect(cornerRadius: 10))
        .overlay {
            if selected {
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(contrast == .increased ? Look.quiet : Look.rule, lineWidth: 1)
                    .allowsHitTesting(false)
            }
        }
        .padding(.horizontal, -12)
        .contentShape(.rect)
        .onHover { hovered = $0 }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction(named: "Copy", copy)
    }

    private func transcript(_ text: String) -> some View {
        Text(text)
            .font(Look.reading)
            .lineSpacing(Look.readingLeading)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
    }
}
