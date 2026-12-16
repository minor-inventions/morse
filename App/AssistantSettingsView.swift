import MorseContext
import MorseCore
import MorseModels
import SwiftUI

/// Settings → Assistant: where answers come from, and whether it may see a picture of the
/// window. Off until picked.
struct AssistantSettingsView: View {
    let model: AppModel
    @Bindable var settings: AssistantSettings
    let open: (ProviderItem) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Look.Space.x12) {
            note(howToAsk)
            if settings.isOn && !settings.spokenQuestionsOnly {
                SwitchRow("Also send a picture of the window", isOn: $settings.seesPictures)
                note(
                    "When you ask or check a walkthrough step, your assistant gets the front window’s text. Morse skips private screens. Pictures require Screen Recording."
                )
            }
            if model.assistantMayAct {
                SearchSettingsSection(settings: model.providers) { open(.exa) }
            }
            ComputerUseSection(model: model)
            DecisionModelSection(settings: model.providers, open: open)
        }
        .onChange(of: settings.seesPictures) { _, on in
            // Asked only now, when the user turns pictures on.
            if on, !ScreenPicture.isAllowed { ScreenPicture.askToAllow() }
        }
    }

    /// Names the assistant's key as set in Settings → Shortcuts.
    private var howToAsk: String {
        guard settings.isOn else { return "The assistant shortcut is off." }
        let key = model.heardAskKeys.holdKey?.label ?? model.heardAskKeys.tapKey?.label
        let start = key.map { "Ask with \($0)." } ?? "Set a shortcut on the Assistant page."
        let hint =
            settings.spokenQuestionsOnly
            ? "" : " Point or circle with the mouse as you ask, or say “Walk me through this.”"
        return start + hint + " Morse answers out loud. Press the key or Esc to stop it."
    }

    private func note(_ text: String) -> some View {
        Text(text).settingsNote()
    }
}
