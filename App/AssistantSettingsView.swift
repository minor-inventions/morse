import MorseCore
import MorseModels
import SwiftUI

/// Settings → Assistant: the model Do it plans with, and how it acts. Off until picked.
struct AssistantSettingsView: View {
    let model: AppModel
    @Bindable var settings: AssistantSettings

    var body: some View {
        VStack(alignment: .leading, spacing: Look.Space.x12) {
            if let cut = settings.cutBrain { note("\(cut) is no longer supported — continue with ChatGPT.") }
            ComputerUseSection(model: model)
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).settingsNote()
    }
}
