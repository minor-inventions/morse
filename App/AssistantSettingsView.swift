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

            if settings.isOn && !settings.spokenQuestionsOnly {
                SwiftUI.Section {
                    Toggle("Also send a picture of the window", isOn: $settings.seesPictures)
                } footer: {
                    note(
                        "Morse reads the text in the front window when you ask, never while a password is on screen. A picture helps with charts and images, and needs Screen Recording."
                    )
                }
            }
            if settings.isOn {
                VoiceSettingsSection(settings: settings)
                if model.assistantMayAct { SearchSettingsSection(settings: settings) }
            }
        }
        .formStyle(.grouped)
        .onChange(of: settings.localVoice) { model.useAssistant() }
        .onChange(of: settings.seesPictures) { _, on in
            // Asked only now, when the user turns pictures on.
            if on, !ScreenPicture.isAllowed { ScreenPicture.askToAllow() }
        }
    }

    /// Names the assistant's key as set in Settings → Keys (ADR 0037).
    private var howToAsk: String {
        guard settings.isOn else { return "The assistant shortcut and wake word are off. You can still dictate." }
        let key = model.askKeys.holdKey?.label ?? model.askKeys.tapKey?.label
        let wake = model.wakeTesting ? ", or say “\(WakeModel.bundled.shown)” when listening is on in Keys" : ""
        let start = key.map { "Ask with \($0)\(wake)." } ?? "Set a key to ask with in Keys\(wake)."
        return start + " Morse answers out loud; press the key or Esc to stop it."
    }

    @ViewBuilder private var cloud: some View {
        SwiftUI.Section {
            Picker("Provider", selection: $settings.cloud) {
                ForEach(AssistantSettings.Cloud.available, id: \.self) { Text($0.name).tag($0) }
            }
            if settings.cloud == .chatGPT {
                ChatGPTAccountField(settings: settings)
            } else if settings.spokenQuestionsOnly, let connection = settings.connection {
                AgentAccountField(settings: settings, connection: connection).id(connection)
            } else {
                AssistantKeyField(settings: settings, provider: settings.cloud).id(settings.cloud)
                AssistantModelField(
                    settings: settings, connection: settings.connection, modelID: $settings.cloudModel,
                    suggestion: settings.cloud.suggestedModel
                )
                .id(settings.connection)
            }
        } footer: {
            if settings.cloud == .claudeCode {
                note(
                    "Claude Code uses the account in its default profile. It sends your question and recent conversation as text. Usage can cost credits even with a subscription. Your screen and audio stay on this Mac."
                )
            } else if settings.cloud == .antigravity {
                note(
                    "Google receives your question and recent conversation as text under the CLI’s current account, even if you switch accounts elsewhere. Antigravity can save chats when Morse history is off. Your screen and audio stay on this Mac."
                )
            } else {
                note(
                    "Your question and the text in the front window go to \(settings.cloud.name). Your voice stays on this Mac."
                )
            }
        }
    }

    @ViewBuilder private var local: some View {
        SwiftUI.Section {
            TextField("Server", text: $settings.localAddress, prompt: Text(AssistantSettings.localAddress))
            AssistantModelField(
                settings: settings, connection: settings.connection, modelID: $settings.localModel,
                suggestion: AssistantSettings.localModel
            )
            .id(settings.connection)
        } footer: {
            note(
                "Any server on this Mac that speaks OpenAI's API: mlx_vlm.server, LM Studio, Ollama. Nothing leaves this Mac."
            )
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).settingsNote()
    }
}
