import MorseModels
import SwiftUI

struct VoiceSettingsSection: View {
    let settings: AssistantSettings
    @Binding var voice: String
    @State private var mine: [FishAudioVoices.Voice] = []
    @State private var loading = false
    @State private var message: String?

    var body: some View {
        TextField("Voice ID", text: $voice, prompt: Text("Default voice"))
        Text("Leave this blank for the default. If Fish Audio fails, this Mac speaks.").settingsNote()
        HStack {
            Button("Load my voices") { loading = true }.reviewButton().disabled(loading)
            if loading { ProgressView().controlSize(.small) }
            if !mine.isEmpty {
                Menu("Choose…") {
                    ForEach(mine) { entry in Button(entry.title) { voice = entry.id } }
                }
            }
        }
        .task(id: loading) {
            guard loading, !AppDefaults.snapshotting else { return }
            defer { loading = false }
            do {
                let voices = try await settings.myFishVoices()
                guard !Task.isCancelled else { return }
                mine = voices
                message = voices.isEmpty ? "No saved voices. Enter a voice ID." : nil
            } catch {
                if !Task.isCancelled { message = "Couldn’t load voices. Try again or enter a voice ID." }
            }
        }
        if let message { Text(message).settingsNote() }
    }
}
