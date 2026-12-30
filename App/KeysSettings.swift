import MorseKeys
import SwiftUI

extension AppModel {
    var assistantKeyHint: String {
        if AppDefaults.launch == .companion { return AppDefaults.companionStatus }
        guard assistant.isOn else { return "Turn on Assistant to use its shortcut." }
        guard !doing.keyLabel.isEmpty else { return "Choose an available shortcut for Assistant." }
        return "Hold \(doing.keyLabel), say what to do, then let go. Press Esc twice to stop."
    }
}

/// Settings → Shortcuts: how to start each thing. Dictation's keys, then the assistant's keys.
struct ShortcutsSettings: View {
    @Bindable var model: AppModel

    var body: some View {
        @Bindable var doing = model.doing
        Form {
            Section {
                ActionKeys(model: model, action: .dictate)
            } header: {
                Text("Dictation")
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
                LabeledContent("Ask Morse") {
                    ShortcutField(
                        shortcut: $doing.shortcut, monitor: model.keyMonitor,
                        refuse: model.doing.refused
                    )
                    .disabled(model.shortcutEditorBusy)
                }
            } header: {
                Text("Assistant")
            } footer: {
                if AppDefaults.launch != .companion {
                    if model.assistant.isOn {
                        Text(model.assistantKeyHint).settingsNote()
                    } else {
                        Button("Set up Assistant") { MainWindow.settings.push(.task(.assistant)) }.settingsLink()
                    }
                }
            }
        }
        .formStyle(.hairline)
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
