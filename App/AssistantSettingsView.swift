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
    let open: () -> Void

    var body: some View {
        Form {
            SwiftUI.Section {
                ProviderSummary(model: model, task: .assistant, open: open)
                ProviderSummary(model: model, task: .voice, open: open)
            } footer: {
                note(howToAsk)
            }

            if settings.isOn && !settings.spokenQuestionsOnly {
                SwiftUI.Section {
                    SwitchRow("Also send a picture of the window", isOn: $settings.seesPictures)
                } footer: {
                    note(
                        "When you ask or check a walkthrough step, your assistant gets the front window’s text. Morse skips private screens. Pictures help with charts and require Screen Recording."
                    )
                }
            }
            if model.assistantMayAct { SearchSettingsSection(settings: model.providers, open: open) }
        }
        .formStyle(.hairline)
        .onChange(of: settings.seesPictures) { _, on in
            // Asked only now, when the user turns pictures on.
            if on, !ScreenPicture.isAllowed { ScreenPicture.askToAllow() }
        }
    }

    /// Names the assistant's key as set in Settings → Shortcuts (ADR 0037).
    private var howToAsk: String {
        guard settings.isOn else { return "The assistant shortcut and wake word are off. You can still dictate." }
        let key = model.askKeys.holdKey?.label ?? model.askKeys.tapKey?.label
        let wake = model.wakeTesting ? ", or say “\(WakeModel.bundled.shown)” when listening is on in Shortcuts" : ""
        let start = key.map { "Ask with \($0)\(wake)." } ?? "Set an Ask shortcut in Shortcuts\(wake)."
        let hint =
            settings.spokenQuestionsOnly
            ? "" : " Point or circle with the mouse as you ask, or say “Walk me through this.”"
        return start + hint + " Morse answers out loud. Press the key or Esc to stop it."
    }

    private func note(_ text: String) -> some View {
        Text(text).settingsNote()
    }
}
