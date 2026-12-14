import MorseModels
import SwiftUI

struct SearchSettingsSection: View {
    let settings: AssistantSettings
    let open: () -> Void

    var body: some View {
        SwiftUI.Section {
            LabeledContent("Web search") {
                Button(settings.hasSearchKey ? "Exa · Key saved" : "Browser", action: open)
            }
        } footer: {
            Text(
                "When you ask to search, only the search words go to Exa. Without a key, the search opens in your browser."
            ).settingsNote()
        }
    }
}
