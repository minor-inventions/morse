import MorseContext
import MorseCore
import MorseModels
import MorseWake
import SwiftUI

/// Settings → Assistant: where answers come from, and whether it may see a picture of the
/// window (docs/adr/0025-morse-looks-at-the-screen-only-when-asked-access.md,
/// docs/adr/0026-the-assistant-s-model-is-a-provider-the-user-pic.md). Off until picked.
struct AssistantSettingsView: View {
    let model: AppModel
    @Bindable var settings: AssistantSettings
    @State private var key = ""
    @State private var keyError: String?

    var body: some View {
        Form {
            SwiftUI.Section {
                Picker("Answers come from", selection: $settings.brain) {
                    Text("Off").tag(AssistantSettings.Brain.off)
                    Text("A cloud model").tag(AssistantSettings.Brain.cloud)
                    Text("A server on this Mac").tag(AssistantSettings.Brain.local)
                }
            } footer: {
                note(howToAsk)
            }

            switch settings.brain {
            case .off: EmptyView()
            case .cloud: cloud
            case .local: local
            }

            if settings.isOn {
                SwiftUI.Section {
                    Toggle("Also send a picture of the window", isOn: $settings.seesPictures)
                } footer: {
                    note(
                        "Morse reads the text in the front window when you ask, never while a password is on screen. A picture helps with charts and images, and needs Screen Recording."
                    )
                }
                VoiceSettingsSection(settings: settings)
                if model.assistantMayAct { SearchSettingsSection(settings: settings) }
            }
        }
        .formStyle(.grouped)
        .onChange(of: settings.brain) { model.useAssistant() }
        .onChange(of: settings.localVoice) { model.useAssistant() }
        .onChange(of: settings.seesPictures) { _, on in
            // Asked only now, when the user turns pictures on.
            if on, !ScreenPicture.isAllowed { ScreenPicture.askToAllow() }
        }
        .onDisappear { save() }
    }

    /// Names the assistant's key as set in Settings → Keys (ADR 0037).
    private var howToAsk: String {
        let key = model.askKeys.holdKey?.label ?? model.askKeys.tapKey?.label
        let wake = model.wakeTesting ? ", or say “\(WakeModel.bundled.shown)” when listening is on in Keys" : ""
        let start = key.map { "Ask with \($0)\(wake)." } ?? "Set a key to ask with in Keys\(wake)."
        return start + " Morse answers out loud; press the key or Esc to stop it."
    }

    @ViewBuilder private var cloud: some View {
        SwiftUI.Section {
            Picker("Provider", selection: $settings.cloud) {
                ForEach(AssistantSettings.Cloud.allCases, id: \.self) { Text($0.name).tag($0) }
            }
            TextField("Model", text: $settings.cloudModel, prompt: Text(settings.cloud.suggestedModel))
            if settings.hasKey {
                LabeledContent("API key") {
                    Text("Uses the \(settings.cloud.name) key in your Keychain").foregroundStyle(.secondary)
                }
            } else {
                SecureField("API key", text: $key, prompt: Text("Paste your key"))
                    .onSubmit { save() }
                if let keyError { Text(keyError).foregroundStyle(.red) }
            }
        } footer: {
            note(
                "Your question and the text in the front window go to \(settings.cloud.name). Your voice stays on this Mac."
            )
        }
    }

    @ViewBuilder private var local: some View {
        SwiftUI.Section {
            TextField("Server", text: $settings.localAddress, prompt: Text(AssistantSettings.localAddress))
            TextField("Model", text: $settings.localModel, prompt: Text(AssistantSettings.localModel))
        } footer: {
            note(
                "Any server on this Mac that speaks OpenAI's API: mlx_vlm.server, LM Studio, Ollama. Nothing leaves this Mac."
            )
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    private func save() {
        guard !key.isEmpty else { return }
        do {
            try settings.setKey(key)
            key = ""
            keyError = nil
        } catch {
            keyError = "Couldn't save the key: \(error.localizedDescription)"
        }
    }
}
