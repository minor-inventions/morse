import MorseModels
import SwiftUI

struct SearchSettingsSection: View {
    let settings: ProviderSettings
    let open: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Look.Space.x8) {
            LabeledContent("Web search") {
                Button(settings.hasKey(.exa) ? "Exa · Key saved" : "Browser", action: open).settingsLink()
            }

            Text(
                "When you ask to search, only the search words go to Exa. Without a key, the search opens in your browser."
            ).settingsNote()
        }
    }
}
