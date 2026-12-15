import MorseKeys
import MorseWake
import SwiftUI

/// Settings → Shortcuts: how to start each thing. Dictation's keys, then the assistant's keys and
/// its wake word (docs/adr/0037-the-wake-word-is-the-assistant-s-and-each-action.md). The wake
/// word shows only behind its test switch, until Savi's voice test passes (ADR 0020).
struct ShortcutsSettings: View {
    @Bindable var model: AppModel

    var body: some View {
        @Bindable var control = model.control
        Form {
            Section {
                ActionKeys(model: model, action: .dictate)
                    .disabled(model.shortcutEditorBusy)
            } header: {
                Text("Dictation")
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    if !model.dictationEnabled { Text("Turn on Dictation in its tab to use these keys.") }
                    Text(
                        model.keys.separate
                            ? "Hold one key to talk until you let go. Tap the other to talk hands-free until you tap it again."
                            : "Hold the key to talk until you let go. Tap it to talk hands-free until you tap it again."
                    )
                    Text(
                        "A modifier like right ⌥ works on its own, and still types ⌥ characters. Hands-free: Esc cancels, and 2 minutes of silence stops it."
                    )
                    if model.keys.usesFunctionKey || model.askKeys.usesFunctionKey {
                        Text(
                            "To stop macOS using 🌐 Fn too, set \"Press 🌐 key to\" to \"Do Nothing\" in System Settings → Keyboard."
                        )
                    }
                }
                .settingsNote()
            }
            Section {
                ActionKeys(model: model, action: .ask)
                    .disabled(model.shortcutEditorBusy)
                if model.wakeTesting {
                    SwitchRow("Listen for “\(WakeModel.bundled.shown)”", isOn: $model.wakeWord)
                        .disabled(!model.assistant.isOn)
                }
            } header: {
                Text("Assistant")
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    if model.assistant.isOn {
                        Text(
                            "Hold the key to ask until you let go. Tap it to ask hands-free: Morse stops listening when you're done."
                        )
                        if model.wakeTesting {
                            Text("The orange mic dot stays on while Morse listens for it.")
                        }
                    } else {
                        Text("The shortcut works when Assistant is on.")
                        Button("Assistant models…") { MainWindow.settings.push(.task(.assistant)) }
                            .settingsLink()
                            .font(Look.body)
                    }
                }
                .settingsNote()
            }
            Section {
                LabeledContent("Control Mac") {
                    ShortcutField(
                        shortcut: $control.shortcut, monitor: model.keyMonitor,
                        refuse: model.control.refused
                    )
                    .disabled(model.shortcutEditorBusy)
                }
            } header: {
                Text("Control")
            } footer: {
                Text(
                    "Tap to type or hold to speak. Routine steps start right away. Stop keeps the bar open. Esc closes it."
                )
                .settingsNote()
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
        let dictation = action == .dictate
        VStack(alignment: .leading, spacing: Look.Space.x12) {
            Text(title + " shortcut").font(Look.section).accessibilityAddTraits(.isHeader)
            ActionKeys(model: model, action: action)
                .disabled(model.shortcutEditorBusy)
            Text(
                model.shortcutEditorBusy
                    ? "Finish the current task to change shortcuts."
                    : dictation
                        ? "Hold to dictate. Tap to go hands-free, then tap again to finish."
                        : "Hold to ask, or tap once and Morse stops when you finish speaking."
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
        let keys = action == .dictate ? $model.keys : $model.askKeys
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
            LabeledContent(action == .dictate ? "Dictate" : "Ask") {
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
