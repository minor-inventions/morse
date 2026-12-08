import MorseCore
import MorseInsert
import SwiftUI

/// What you see when you click the mark in the menu bar: what Morse is doing, when
/// there's something to say; the last few dictations as a tight list; three menu items.
/// Click a dictation (or pick one with the arrow keys and press Return) to copy it.
/// Right-click it to fix a word Morse got wrong.
struct StatusView: View {
    let model: AppModel
    let updates: Updates
    @Environment(\.openWindow) private var openWindow
    @State private var selected: RecentDictations.Entry.ID?
    @State private var hovered: RecentDictations.Entry.ID?
    @State private var copied: RecentDictations.Entry.ID?
    @State private var fixing: RecentDictations.Entry?
    @FocusState private var focused: Bool

    /// Enough to find what you just said. Everything since Morse started is in Home.
    static let shown = 6

    private var entries: [RecentDictations.Entry] { Array(model.recent.entries.prefix(Self.shown)) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !model.isReady {
                status
                Divider().padding(.vertical, 5)
            }
            if let fixing {
                FixWords(text: fixing.text, model: model) { self.fixing = nil }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 6)
                Divider().padding(.vertical, 5)
            } else if entries.isEmpty {
                if model.isReady {
                    empty
                    Divider().padding(.vertical, 5)
                }
            } else {
                list
                Divider().padding(.vertical, 5)
            }
            MenuItem("Open Morse", shortcut: "⌘,") { SettingsWindow.open(with: openWindow, at: .home) }
                .keyboardShortcut(",")
            if updates.isAvailable {
                MenuItem("Check for Updates…") { updates.checkNow() }
            }
            MenuItem("Quit Morse", shortcut: "⌘Q") { NSApplication.shared.terminate(nil) }
                .keyboardShortcut("q")
        }
        .padding(5)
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
            Text(model.status)
                .fixedSize(horizontal: false, vertical: true)
            if let fix = model.currentProblem?.fix {
                Button(fix.label) { model.fixProblem() }
            }
            if let loading = model.speechModels.loading {
                ModelProgress(loading: loading)
            }
            if let failure = model.speechModels.failure {
                Text(failure)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 9)
        .padding(.top, 6)
        .padding(.bottom, 2)
    }

    private var empty: some View {
        Text(model.holdKey.map { "Nothing yet. Hold \($0) in any app and talk." } ?? model.howTo)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 9)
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
                .lineLimit(2)
                .truncationMode(.tail)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(copied ? "Copied" : age)
                .font(.system(size: 11).monospacedDigit())
                .foregroundStyle(.secondary)
                .fixedSize()
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(highlighted ? Color.primary.opacity(0.08) : .clear, in: .rect(cornerRadius: 6))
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

/// An app's icon at 16 pt, from its bundle ID. Empty space when macOS can't find it,
/// so the text still lines up.
private struct AppIcon: View {
    let bundleID: String?
    @MainActor private static var cache: [String: NSImage] = [:]

    var body: some View {
        Group {
            if let image = Self.image(bundleID) {
                Image(nsImage: image).resizable()
            } else {
                Color.clear
            }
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
        Button(action: action) {
            HStack {
                Text(title)
                Spacer(minLength: 8)
                if let shortcut {
                    Text(shortcut).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 9)
            .frame(height: 24)
            .background(hovering ? Color.primary.opacity(0.08) : .clear, in: .rect(cornerRadius: 6))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

/// A dictation as words you can click. Click one it got wrong (shift-click another to
/// take in the words between), type how it's written, press Return. Esc goes back to
/// the list. The fix teaches Morse for next time; it doesn't change what was pasted.
private struct FixWords: View {
    let text: String
    let model: AppModel
    let done: () -> Void
    @State private var anchor: Int?
    @State private var end: Int?
    @State private var typed = ""
    @State private var saved: String?
    @FocusState private var typing: Bool

    private var words: [String] { ClickedWords.split(text) }

    private var picked: ClosedRange<Int>? {
        guard let anchor, let end else { return nil }
        return min(anchor, end)...max(anchor, end)
    }

    private var heard: String? {
        guard let anchor, let end else { return nil }
        return ClickedWords.text(words, from: anchor, to: end)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Flow(spacing: 0) {
                ForEach(Array(words.enumerated()), id: \.offset) { index, word in
                    Text(word)
                        .foregroundStyle(picked?.contains(index) == true ? Color.primary : .secondary)
                        .padding(.horizontal, 2)
                        .background(
                            RoundedRectangle(cornerRadius: 3)
                                .fill(picked?.contains(index) == true ? Color.accentColor.opacity(0.25) : .clear)
                        )
                        .contentShape(Rectangle())
                        .onTapGesture { pick(index) }
                        .help("Click to fix this word. Shift-click to take in more words.")
                }
            }
            if let heard {
                TextField("How it's written", text: $typed)
                    .textFieldStyle(.roundedBorder)
                    .focused($typing)
                    .onSubmit { save(heard) }
                    .onExitCommand { cancel() }
                Text("Return saves \u{201C}\(heard)\u{201D} for next time. Esc cancels.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else if let saved {
                Text(saved)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Text("Click the word Morse got wrong.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .onExitCommand { anchor == nil ? done() : cancel() }
        #if DEBUG
            .onAppear(perform: pickForSnapshot)
        #endif
    }

    #if DEBUG
        /// Snapshots only: start with the words the snapshot driver picked.
        private func pickForSnapshot() {
            guard let pick = model.snapshotPick else { return }
            model.snapshotPick = nil
            anchor = pick.from
            end = pick.to
            typed = pick.typed
            typing = true
        }
    #endif

    private func pick(_ index: Int) {
        if anchor != nil, NSEvent.modifierFlags.contains(.shift) {
            end = index
        } else {
            anchor = index
            end = index
        }
        typed = heard.map { $0.trimmingCharacters(in: .punctuationCharacters) } ?? ""
        saved = nil
        typing = true
    }

    private func save(_ heard: String) {
        let written = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !written.isEmpty else { return cancel() }
        if model.learn(heard: heard, written: written) {
            saved = "Learned: \u{201C}\(heard)\u{201D} \u{2192} \(written). Your next dictation will use it."
        } else {
            saved = "Couldn't save that fix."
        }
        anchor = nil
        end = nil
    }

    private func cancel() {
        anchor = nil
        end = nil
        typed = ""
    }
}

/// Lays words out left to right, wrapping like text.
private struct Flow: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var row: CGFloat = 0
        var widest: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                y += row + spacing
                x = 0
                row = 0
            }
            x += size.width + spacing
            widest = max(widest, x - spacing)
            row = max(row, size.height)
        }
        return CGSize(width: proposal.width ?? widest, height: y + row)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var row: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX {
                y += row + spacing
                x = bounds.minX
                row = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            row = max(row, size.height)
        }
    }
}
