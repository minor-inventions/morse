import MorseKeys
import MorseText
import SwiftUI

/// Settings → Shortcuts: how to start each thing.
struct ShortcutsSettings: View {
    @Bindable var model: AppModel

    private var searchKeyWorks: Bool {
        model.searchKey.map { model.refusedForSearch($0) == nil } ?? false
    }

    var body: some View {
        Form {
            Section {
                ActionKeys(model: model, action: .dictate)
            } header: {
                Text(SettingsPresentation.label(.dictation))
            } footer: {
                if AppDefaults.launch == .companion {
                    Text(AppDefaults.companionStatus).settingsNote()
                } else {
                    VStack(alignment: .leading, spacing: 6) {
                        if !model.dictationEnabled {
                            Button("Turn on Dictation") { model.dictationEnabled = true }.settingsLink()
                        }
                        Text(
                            model.keys.separate
                                ? "Hold one key to talk until you let go. Tap the other to talk hands-free until you tap it again."
                                : "Hold the key to talk until you let go. Tap it to talk hands-free until you tap it again."
                        )
                        Text(
                            "A modifier like right ⌥ works on its own, and still types ⌥ characters. Hands-free: Esc cancels, and 2 minutes of silence stops it."
                        )
                        if model.keys.usesFunctionKey {
                            Text(
                                "To stop macOS using 🌐 Fn too, set \"Press 🌐 key to\" to \"Do Nothing\" in System Settings → Keyboard."
                            )
                        }
                    }
                    .settingsNote()
                }
            }
            Section {
                LabeledContent("Search this Mac") {
                    ShortcutField(
                        shortcut: $model.searchKey, monitor: model.keyMonitor, refuse: model.refusedForSearch
                    )
                    .disabled(model.shortcutEditorBusy)
                }
            } header: {
                Text("Search")
            } footer: {
                if AppDefaults.launch != .companion, let key = model.searchKey {
                    Text(
                        model.refusedForSearch(key).map { "\(key.label) is unavailable. \($0)" }
                            ?? "Press it anywhere to find an app or a file."
                    ).settingsNote()
                }
            }
            Section {
                meetingKey("Highlight", shortcut: $model.meetingKeys.highlight)
                meetingKey("Quick note", shortcut: $model.meetingKeys.quickNote)
            } header: {
                Text("Meetings")
            } footer: {
                Text(
                    "Only while recording. Press Highlight again for emphasis or Quick note again to open the notepad."
                )
                .settingsNote()
            }
        }
        .formStyle(.hairline)
        // A key that was taken at launch wasn't registered. Once it's free, make the note true.
        .onChange(of: searchKeyWorks, initial: true) {
            if searchKeyWorks, !model.keyMonitor.paused { model.useSearchKey() }
        }
    }

    @ViewBuilder private func meetingKey(_ title: String, shortcut: Binding<Shortcut?>) -> some View {
        LabeledContent(title) {
            HStack(spacing: Look.Space.x8) {
                ShortcutField(shortcut: shortcut, monitor: model.keyMonitor) { key in
                    model.refusedForMeeting(key, replacing: shortcut.wrappedValue)
                }
                if shortcut.wrappedValue != nil {
                    Button {
                        shortcut.wrappedValue = nil
                    } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(Look.quiet)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear \(title) shortcut")
                    .help("Clear shortcut")
                }
            }
            .disabled(model.shortcutEditorBusy || AppDefaults.launch == .companion)
        }
        if let key = shortcut.wrappedValue, SystemShortcuts.enabled().contains(key) {
            Text("macOS already uses \(key.label). Choose another shortcut.").settingsNote()
        }
    }
}

struct ShortcutEditor: View {
    let model: AppModel
    let action: Action
    let title: String

    var body: some View {
        VStack(alignment: .leading, spacing: Look.Space.x12) {
            Text(title + " shortcut").font(Look.section).accessibilityAddTraits(.isHeader)
            ActionKeys(model: model, action: action)
            Text(
                model.shortcutEditorBusy
                    ? "Finish the current task to change shortcuts."
                    : "Hold to dictate. Tap to go hands-free, then tap again to finish."
            )
            .settingsNote()
        }
        .labeledContentStyle(RowLabeledContentStyle())
        .font(Look.body)
        .foregroundStyle(Look.ink)
        .frame(width: Look.shortcutEditorWidth)
        .padding(Look.Space.x16)
    }
}

/// The tab popover and Shortcuts page edit the same bindings and check the same conflicts.
struct ActionKeys: View {
    @Bindable var model: AppModel
    let action: Action
    @State private var conflict: String?

    var body: some View {
        fields.disabled(model.shortcutEditorBusy)
    }

    @ViewBuilder private var fields: some View {
        let keys = $model.keys
        let refuse = model.refusal(for: action)
        LabeledContent("Keys") {
            Picker("Keys", selection: separate(keys, refuse: refuse)) {
                Text("One key").tag(false)
                Text("Hold and tap").tag(true)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            .onChange(of: keys.wrappedValue) { old, new in
                if old.separate == new.separate { conflict = nil }
            }
        }
        if let conflict { Text(conflict).settingsNote() }
        if keys.wrappedValue.separate {
            LabeledContent("Hold") {
                ShortcutField(shortcut: keys.hold, monitor: model.keyMonitor, refuse: refuse)
            }
            LabeledContent("Tap") {
                ShortcutField(shortcut: keys.tap, monitor: model.keyMonitor, refuse: refuse)
            }
        } else {
            LabeledContent("Dictate") {
                ShortcutField(shortcut: keys.one, monitor: model.keyMonitor, refuse: refuse)
            }
        }
    }

    private func separate(
        _ keys: Binding<KeyBindings>, refuse: @escaping (Shortcut) -> String?
    ) -> Binding<Bool> {
        Binding(
            get: { keys.wrappedValue.separate },
            set: { separate in
                conflict = nil
                keys.wrappedValue = keys.wrappedValue.changingLayout(separate: separate) { key in
                    guard let reason = refuse(key) else { return true }
                    conflict = "\(key.label) is unavailable. \(reason)"
                    return false
                }
            })
    }
}
