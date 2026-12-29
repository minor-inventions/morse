import MorseAgentWaiting
import MorseDictation
import MorseMacPaste
import MorseShell
import SwiftUI

/// What you see when you click the mark in the menu bar: what Morse is doing, when
/// there's something to say; the last few dictations as a tight list; menu commands.
/// Click a dictation (or pick one with the arrow keys and press Return) to copy it.
/// Right-click it to fix a word Morse got wrong.
struct StatusView: View {
    let model: AppModel
    let updates: Updates
    @Environment(\.openWindow) private var openWindow
    @State private var selected: RecentDictations.Entry.ID?
    @State private var hovered: RecentDictations.Entry.ID?
    @State private var fixing: RecentDictations.Entry?
    @FocusState private var focused: Bool

    /// Enough to find what you just said. History shows the last week.
    static let shown = 6

    /// Dictations only: an earlier Morse's Ask kept questions and answers in the same history.
    private var entries: [RecentDictations.Entry] {
        Array(model.recent.entries.lazy.filter { $0.answer == nil }.prefix(Self.shown))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !model.isReady {
                status
                Hairline().padding(.vertical, 6)
            }
            if let fixing {
                FixWords(text: fixing.text, model: model) { self.fixing = nil }
                    .padding(.horizontal, Look.Row.inset)
                    .padding(.vertical, 6)
                Hairline().padding(.vertical, 6)
            } else if entries.isEmpty {
                if model.isReady {
                    empty
                    Hairline().padding(.vertical, 6)
                }
            } else {
                if let fix = model.suggestedSpelling {
                    SpellingOffer(model: model, fix: fix).id(fix.heard + fix.written)
                    Hairline().padding(.vertical, Look.Space.x4)
                }
                list
                Hairline().padding(.vertical, 6)
            }
            // Kept in memory since the counts last changed: opening the popover counts nothing.
            if let insights = model.history.insights {
                PopoverInsightRow(insights: insights) {
                    StatusMenu.dismiss()
                    MainWindow.open(with: openWindow, at: PopoverInsightRow.page)
                }
                Hairline().padding(.vertical, 6)
            }
            AssistantSwitchRow(model: model)
            MenuItem(model.meetings.notes.recording == nil ? "Take Meeting Notes Now" : "Stop Taking Notes") {
                StatusMenu.dismiss()
                model.meetings.toggle()
            }
            if model.meetings.notes.muted || model.meetings.notes.noting {
                MenuItem(model.meetings.notes.noting ? "Finish Your Note" : "Add a Note While Muted") {
                    StatusMenu.dismiss()
                    model.meetings.note()
                }
            }
            MenuItem("Open Morse") { MainWindow.open(with: openWindow, at: .home) }
            MenuItem("Export Diagnostics…") {
                model.exportDiagnostics()
            }
            #if DEBUG
                if model.diagnostics.capture.session != nil {
                    if !model.diagnostics.capture.items.isEmpty {
                        MenuItem("Save Visual Replay…") {
                            model.saveReplay()
                        }
                    }
                    MenuItem("Discard Visual Capture") { model.diagnostics.capture.clear() }
                } else {
                    MenuItem("Capture Visuals for Replay…") {
                        model.confirmCapture()
                    }
                }
                // Agents waiting, until the idle face shows them: each row goes back to its
                // session and clears it, as a click on the face will.
                ForEach(model.agentsWaiting.items) { item in
                    MenuItem(
                        "\(item.state == .needsYou ? "Needs you" : "Done"): \(item.tool) · \(item.folderName ?? "no folder")"
                    ) { model.openWaitingAgent(item.key) }
                }
            #endif
            MenuItem("Settings…", shortcut: "⌘,") { MainWindow.openSettings(with: openWindow) }
                .keyboardShortcut(",")
            if updates.isAvailable {
                MenuItem("Check for Updates…") { updates.checkNow() }
            }
            Hairline().padding(.vertical, Look.Space.x4)
            MenuItem("Quit Morse", shortcut: "⌘Q") { NSApplication.shared.terminate(nil) }
                .keyboardShortcut("q")
        }
        .font(Look.body)
        .padding(Look.Space.x4)
        .frame(width: 320, alignment: .leading)
        .modifier(MenuBarFit())
        // The popover keeps its state between openings: start each one on the list.
        // Reset on closing, so the next opening is measured with what it shows.
        .onDisappear(perform: reset)
        .onAppear {
            reset()
            model.history.refreshInsightsForToday()
        }
        #if DEBUG
            .task { pickForSnapshot() }
        #endif
    }

    /// What Morse is doing, when that's more than "ready": listening, working, a
    /// problem and its fix, the speech model loading.
    private var status: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 8) {
                model.mark.view(height: 12).padding(.top, 2).accessibilityHidden(true)
                Text(model.status)
                    .font(Look.bodyStrong)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(Look.ink)
            if let fix = model.currentProblem?.fix {
                Button(fix.label) {
                    StatusMenu.dismiss()
                    model.fixProblem()
                }.morseButton(primary: true)
            }
            if let loading = model.speechModels.loading {
                ModelProgress(loading: loading)
            }
            if let failure = model.speechModels.failure {
                Text(failure)
                    .foregroundStyle(Look.quiet)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, Look.Row.inset)
        .padding(.top, 6)
        .padding(.bottom, 2)
    }

    private var empty: some View {
        Text(model.holdKey.map { "Nothing yet. Hold \($0) in any app and talk." } ?? model.howTo)
            .foregroundStyle(Look.quiet)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, Look.Row.inset)
            .padding(.vertical, 6)
    }

    private var list: some View {
        VStack(spacing: 0) {
            ForEach(entries) { entry in
                DictationRow(
                    entry: entry, highlighted: entry.id == (hovered ?? selected)
                )
                .onTapGesture { copy(entry) }
                .onHover { inside in
                    if inside { hovered = entry.id } else if hovered == entry.id { hovered = nil }
                }
                .contextMenu {
                    Button("Copy") { copy(entry) }
                    Button("Fix a Word…") { fixing = entry }
                        .keyboardShortcut("e", modifiers: .command)
                }
                .accessibilityAction(named: "Fix a word") { fixing = entry }
            }
        }
        .focusable()
        .focused($focused)
        .focusEffectDisabled()
        .onAppear { focused = true }
        .onKeyPress(.upArrow) { move(-1) }
        .onKeyPress(.downArrow) { move(1) }
        .onKeyPress(keys: ["e"]) { key in
            guard key.modifiers == .command, let entry = entries.first(where: { $0.id == selected }) else {
                return .ignored
            }
            fixing = entry
            return .handled
        }
        .onKeyPress(keys: [.return, "c"]) { key in
            guard key.key == .return || key.modifiers == .command,
                let entry = entries.first(where: { $0.id == selected })
            else { return .ignored }
            copy(entry)
            return .handled
        }
    }

    private func reset() {
        fixing = nil
        selected = nil
        hovered = nil
    }

    private func move(_ step: Int) -> KeyPress.Result {
        hovered = nil
        let current = entries.firstIndex { $0.id == selected }
        let index = current.map { $0 + step } ?? (step > 0 ? 0 : entries.count - 1)
        if entries.indices.contains(index) { selected = entries[index].id }
        return .handled
    }

    private func copy(_ entry: RecentDictations.Entry) {
        #if DEBUG
            let board = WindowTrace.on ? WindowTrace.clipboard : NSPasteboard.general
        #else
            let board = NSPasteboard.general
        #endif
        if Inserter.copy(entry.text, to: board) { StatusMenu.dismiss() }
    }

    #if DEBUG
        /// Snapshots only: start with a row selected or being fixed.
        private func pickForSnapshot() {
            guard let row = model.snapshotPopoverRow, entries.indices.contains(row.index) else { return }
            model.snapshotPopoverRow = nil
            selected = entries[row.index].id
            if row.fixing { fixing = entries[row.index] }
        }
    #endif
}

/// One dictation, as dense as a menu: the app it went to (its icon), up to two lines of
/// what you said, and quietly, how long ago.
private struct DictationRow: View {
    let entry: RecentDictations.Entry
    let highlighted: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            AppIcon(bundleID: entry.bundleID)
                .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 3 }
            DictationText(entry.preview, style: Look.body)
                .foregroundStyle(Look.ink)
                .lineSpacing(2)
                .lineLimit(2)
                .truncationMode(.tail)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(age)
                .font(Look.callout, tabular: true)
                .foregroundStyle(Look.quiet)
                .fixedSize()
        }
        .padding(.horizontal, Look.Row.inset)
        .padding(.vertical, Look.Space.x6)
        .background(highlighted ? Look.hover : .clear, in: .rect(cornerRadius: Look.Radius.sm))
        .contentShape(.rect)
        .help(entry.app)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(entry.text)
        .accessibilityValue([entry.app, age].filter { !$0.isEmpty }.joined(separator: ", "))
        .accessibilityAddTraits(highlighted ? [.isButton, .isSelected] : .isButton)
        .accessibilityHint("Copies it")
    }

    private var age: String {
        switch RecentDictations.Age(of: entry.date) {
        case .now: "now"
        case .minutes(let minutes): "\(minutes)m"
        case .today(let date): date.formatted(date: .omitted, time: .shortened)
        case .earlier(let date): date.formatted(.dateTime.month(.abbreviated).day())
        }
    }
}

/// An app's icon at 16 pt, from its bundle ID. The Mac's plain app icon when macOS can't
/// find the app, so every row has one and the text still lines up.
struct AppIcon: View {
    let bundleID: String?
    @MainActor private static var cache: [String: NSImage] = [:]

    var body: some View {
        Group {
            Image(nsImage: Self.image(bundleID) ?? NSWorkspace.shared.icon(for: .application)).resizable()
        }
        .frame(width: 16, height: 16)
        .accessibilityHidden(true)
    }

    @MainActor private static func image(_ id: String?) -> NSImage? {
        guard let id else { return nil }
        if let cached = cache[id] { return cached }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return nil }
        let icon = NSWorkspace.shared.icon(forFile: url.path)
        cache[id] = icon
        return icon
    }
}

/// A row that looks and behaves like an item in a Mac menu: full width, highlighted
/// under the pointer, its shortcut on the right.
private struct MenuItem: View {
    let title: String
    let shortcut: String?
    let action: () -> Void
    @State private var hovering = false

    init(_ title: String, shortcut: String? = nil, action: @escaping () -> Void) {
        self.title = title
        self.shortcut = shortcut
        self.action = action
    }

    var body: some View {
        Button {
            StatusMenu.dismiss()
            action()
        } label: {
            HStack(spacing: 8) {
                Text(title).foregroundStyle(Look.ink)
                Spacer(minLength: 8)
                if let shortcut {
                    Text(shortcut).foregroundStyle(Look.quiet)
                }
            }
            .padding(.horizontal, Look.Row.inset)
            .frame(height: Look.Row.compact)
            .background(hovering ? Look.hover : .clear, in: .rect(cornerRadius: Look.Radius.sm))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}
