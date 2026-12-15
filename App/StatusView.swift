import MorseCore
import MorseInsert
import SwiftUI
import UniformTypeIdentifiers

/// What you see when you click the mark in the menu bar: what Morse is doing, when
/// there's something to say; the last few dictations as a tight list; three menu items.
/// Click a dictation (or pick one with the arrow keys and press Return) to copy it.
/// Right-click it to fix a word Morse got wrong.
struct StatusView: View {
    let model: AppModel
    let updates: Updates
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismiss) private var dismiss
    @AppStorage(UpdateFeed.betaUpdatesKey, store: AppDefaults.shared) private var betaUpdates = false
    @State private var selected: RecentDictations.Entry.ID?
    @State private var hovered: RecentDictations.Entry.ID?
    @State private var copied: RecentDictations.Entry.ID?
    @State private var fixing: RecentDictations.Entry?
    @FocusState private var focused: Bool

    /// Enough to find what you just said. History and Assistant show the last week.
    static let shown = 6

    private var entries: [RecentDictations.Entry] { Array(model.recent.entries.prefix(Self.shown)) }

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
                list
                Hairline().padding(.vertical, 6)
            }
            AssistantSwitchRow(model: model)
            MenuItem(
                "Control Mac…", symbol: "cursorarrow.motionlines",
                shortcut: model.control.display.shortcut
            ) {
                dismiss()
                Task { @MainActor in
                    await Task.yield()
                    model.control.open()
                }
            }
            .disabled(model.phase == .listening || model.phase == .working)
            MenuItem("Open Morse") { MainWindow.open(with: openWindow, at: .home) }
            MenuItem("Settings…", symbol: "gearshape", shortcut: "⌘,") { SettingsWindow.open(with: openWindow) }
                .keyboardShortcut(",")
            if updates.isAvailable {
                if updates.hasBeta {
                    Toggle("Get beta updates", isOn: $betaUpdates)
                        .toggleStyle(.checkbox)
                        .padding(.horizontal, Look.Row.inset)
                        .padding(.vertical, 4)
                }
                MenuItem("Check for Updates…", symbol: "arrow.triangle.2.circlepath") { updates.checkNow() }
            }
            MenuItem("Quit Morse", symbol: "power", shortcut: "⌘Q") { NSApplication.shared.terminate(nil) }
                .keyboardShortcut("q")
        }
        .padding(Look.Space.x4)
        .frame(width: 320, alignment: .leading)
        // The popover keeps its state between openings: start each one on the list.
        // Reset on closing, so the next opening is measured with what it shows.
        .onDisappear(perform: reset)
        .onAppear(perform: reset)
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
                    .font(.headline)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(Look.ink)
            if let fix = model.currentProblem?.fix {
                Button(fix.label) { model.fixProblem() }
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
                    entry: entry, highlighted: entry.id == (hovered ?? selected), copied: entry.id == copied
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
        .onKeyPress(.return) {
            guard let entry = entries.first(where: { $0.id == selected }) else { return .ignored }
            copy(entry)
            return .handled
        }
        .onCopyCommand {
            guard let entry = entries.first(where: { $0.id == selected }) else { return [] }
            return [NSItemProvider(object: entry.text as NSString)]
        }
    }

    private func reset() {
        fixing = nil
        selected = nil
        hovered = nil
        copied = nil
    }

    private func move(_ step: Int) -> KeyPress.Result {
        hovered = nil
        let current = entries.firstIndex { $0.id == selected }
        let index = current.map { $0 + step } ?? (step > 0 ? 0 : entries.count - 1)
        if entries.indices.contains(index) { selected = entries[index].id }
        return .handled
    }

    private func copy(_ entry: RecentDictations.Entry) {
        Inserter.copy(entry.text)
        selected = entry.id
        copied = entry.id
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            if copied == entry.id { copied = nil }
        }
    }

    #if DEBUG
        /// Snapshots only: start with a row selected, copied, or being fixed.
        private func pickForSnapshot() {
            guard let row = model.snapshotPopoverRow, entries.indices.contains(row.index) else { return }
            model.snapshotPopoverRow = nil
            selected = entries[row.index].id
            if row.copied { copied = selected }
            if row.fixing { fixing = entries[row.index] }
        }
    #endif
}

/// One dictation, as dense as a menu: the app it went to (its icon), up to two lines of
/// what you said, and quietly, how long ago.
private struct DictationRow: View {
    let entry: RecentDictations.Entry
    let highlighted: Bool
    let copied: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            AppIcon(bundleID: entry.bundleID)
                .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 3 }
            Text(entry.preview)
                .foregroundStyle(Look.ink)
                .lineSpacing(2)
                .lineLimit(2)
                .truncationMode(.tail)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(copied ? "Copied" : age)
                .font(.callout.monospacedDigit())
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
        .accessibilityValue(copied ? "Copied" : [entry.app, age].filter { !$0.isEmpty }.joined(separator: ", "))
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
private struct AppIcon: View {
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
    let symbol: String?
    let shortcut: String?
    let action: () -> Void
    @State private var hovering = false

    init(_ title: String, symbol: String? = nil, shortcut: String? = nil, action: @escaping () -> Void) {
        self.title = title
        self.symbol = symbol
        self.shortcut = shortcut
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Group {
                    if let symbol {
                        Image(systemName: symbol).foregroundStyle(Look.quiet)
                    } else {
                        Mark.idle.view(height: 12).foregroundStyle(Look.ink)
                    }
                }
                .frame(width: 16)
                .accessibilityHidden(true)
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
