import MorseKeys
import MorseWake
import SwiftUI

/// Settings → Keys: the dictation keys, and the wake word (behind a test switch until
/// Savi's voice test passes; docs/adr/0020-wake-word-in-the-app.md).
struct ShortcutsSettings: View {
    @Bindable var model: AppModel

    var body: some View {
        Form {
            Section {
                Picker("Keys", selection: separate) {
                    Text("One key").tag(false)
                    Text("Separate keys for hold and tap").tag(true)
                }
                if model.keys.separate {
                    LabeledContent("Hold to talk") {
                        ShortcutField(shortcut: $model.keys.hold, monitor: model.keyMonitor)
                    }
                    LabeledContent("Tap to start and stop") {
                        ShortcutField(shortcut: $model.keys.tap, monitor: model.keyMonitor)
                    }
                } else {
                    LabeledContent("Dictate") {
                        ShortcutField(shortcut: $model.keys.one, monitor: model.keyMonitor)
                    }
                }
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
                    if model.keys.usesFunctionKey {
                        Text(
                            "To stop macOS using 🌐 Fn too, set \"Press 🌐 key to\" to \"Do Nothing\" in System Settings → Keyboard."
                        )
                    }
                }
                .font(.callout)
                .foregroundStyle(.secondary)
            }
            if model.wakeTesting {
                Section {
                    Toggle("Say “\(WakeModel.bundled.shown)” to start dictating", isOn: $model.wakeWord)
                } header: {
                    Text("Wake word")
                } footer: {
                    Text("The orange mic dot stays on while Morse listens for it.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
    }

    /// Switching to two keys starts with the one key as the hold key, so
    /// dictation keeps working while the tap key is set.
    private var separate: Binding<Bool> {
        Binding(
            get: { model.keys.separate },
            set: { separate in
                if separate && model.keys.hold == nil { model.keys.hold = model.keys.one }
                model.keys.separate = separate
            })
    }
}
