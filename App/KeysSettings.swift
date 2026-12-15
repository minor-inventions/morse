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
                ActionKeys(
                    keys: $model.keys, name: "Dictate", monitor: model.keyMonitor, refuse: model.refusal(for: .dictate))
            } header: {
                Text("Dictation")
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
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
                ActionKeys(
                    keys: $model.askKeys, name: "Ask", monitor: model.keyMonitor, refuse: model.refusal(for: .ask)
                )
                .disabled(!model.assistant.isOn)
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
                        Button("Choose an assistant model…") { MainWindow.settings.push(.task(.assistant)) }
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
                        refuse: model.control.refused)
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

/// One action's keys: one that holds or taps, or separate keys for each.
private struct ActionKeys: View {
    @Binding var keys: KeyBindings
    let name: String
    let monitor: KeyMonitor
    let refuse: (Shortcut) -> String?

    var body: some View {
        LabeledContent("Keys") {
            Picker("Keys", selection: separate) {
                Text("One key").tag(false)
                Text("Separate keys for hold and tap").tag(true)
            }
            .labelsHidden()
            .fixedSize()
        }
        if keys.separate {
            LabeledContent("Hold to talk") {
                ShortcutField(shortcut: $keys.hold, monitor: monitor, refuse: refuse)
            }
            LabeledContent("Tap to start and stop") {
                ShortcutField(shortcut: $keys.tap, monitor: monitor, refuse: refuse)
            }
        } else {
            LabeledContent(name) {
                ShortcutField(shortcut: $keys.one, monitor: monitor, refuse: refuse)
            }
        }
    }

    /// Switching to two keys starts with the one key as the hold key, so the action keeps
    /// working while the tap key is set.
    private var separate: Binding<Bool> {
        Binding(
            get: { keys.separate },
            set: { separate in
                if separate && keys.hold == nil { keys.hold = keys.one }
                keys.separate = separate
            })
    }
}
