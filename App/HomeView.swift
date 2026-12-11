import MorseCore
import MorseInsert
import SwiftUI

/// Home in the Morse window: what you said in the last week, newest first, with the
/// history switch and Clear History under the heading.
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
            ScrollView {
                VStack(alignment: .leading, spacing: 32) {
                    Text("What you said")
                        .font(Look.display)
                        .tracking(Look.displayTracking)
                        .foregroundStyle(Look.ink)
                        .accessibilityAddTraits(.isHeader)
                        .id("top")
                    historyControls
                    if entries.isEmpty {
                        empty
                    } else {
                        let matches = HistorySearch(model.recent, query: query, calendar: calendar)
                        search(matches, scroll: scroll)
                        if matches.days.isEmpty {
                            Text("No matches").foregroundStyle(Look.quiet)
                        } else {
                            rows(matches, scroll: scroll)
                        }
                    }
                }
                .frame(maxWidth: Look.pageWidth, alignment: .leading)
                .padding(.horizontal, Look.pageInset)
                .padding(.top, Look.pageTop)
                .padding(.bottom, 32)
                .frame(maxWidth: .infinity, alignment: .leading)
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
        HStack(spacing: 16) {
            Toggle("Keep the last 7 days on this Mac", isOn: $model.keepHistory)
                .foregroundStyle(Look.quiet)
            Spacer(minLength: 0)
            Button("Clear History…") { confirmingClear = true }
                .disabled(entries.isEmpty)
        }
        .font(.system(size: 13))
        .padding(.top, -16)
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
            TextField("Search by words or app", text: $query)
                .textFieldStyle(.roundedBorder)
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
            }
        }
        .padding(.top, -16)
    }

    private func rows(_ matches: HistorySearch, scroll: ScrollViewProxy) -> some View {
        VStack(alignment: .leading, spacing: Look.rowGap) {
            ForEach(matches.days) { day in
                dayHeading(day.id)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Look.quiet)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.horizontal, 16)
                ForEach(day.entries) { entry in
                    Row(
                        entry: entry, selected: entry.id == selected, keyboardFocus: focus == .results,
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
        .padding(.horizontal, -16)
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

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 24) {
            Text(entry.date, format: .dateTime.hour().minute())
                .font(.system(size: 13).monospacedDigit())
                .foregroundStyle(Look.quiet)
                .frame(width: 64, alignment: .leading)
            VStack(alignment: .leading, spacing: 4) {
                Text(entry.text)
                    .font(Look.reading)
                    .lineSpacing(Look.readingLeading)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                // A question to the assistant: its answer under it.
                if let answer = entry.answer {
                    Text(answer)
                        .font(Look.reading)
                        .foregroundStyle(Look.quiet)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack {
                    Text(entry.app.isEmpty ? "Unknown app" : entry.app)
                        .foregroundStyle(Look.quiet)
                    if selected, entry.answer == nil {
                        Button("Make Brief…", action: makeBrief)
                            .buttonStyle(.link)
                    }
                }
                .font(.system(size: 12))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Spacer(minLength: 0)
            Button("Copy", action: copy)
                .keyboardShortcut(selected && keyboardFocus ? KeyboardShortcut("c", modifiers: .command) : nil)
                .opacity(selected ? 1 : 0)
                .disabled(!selected)
                .accessibilityHidden(!selected)
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 16)
        .background(selected ? Look.paper2 : .clear, in: .rect(cornerRadius: 6))
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction(named: "Copy", copy)
    }
}
