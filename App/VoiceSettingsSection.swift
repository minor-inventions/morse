import MorseCore
import MorseModels
import SwiftUI

/// Settings → Assistant → Voice: who speaks the answers. On this Mac by default (Kokoro, or
/// Phonon, ADR 0034), or Fish Audio with the user's own key, and which of its voices
/// (docs/adr/0033-cloud-voices-the-user-opts-into-with-their-own-k.md).
struct VoiceSettingsSection: View {
    @Bindable var settings: AssistantSettings
    @State private var key = ""
    @State private var keyError: String?
    /// The voices in the user's own Fish Audio account, once read.
    @State private var mine: [FishAudioVoices.Voice] = []
    @FocusState private var keyFocused: Bool

    var body: some View {
        SwiftUI.Section {
            Picker("Voice", selection: $settings.voice) {
                ForEach(AssistantSettings.Voice.allCases, id: \.self) { Text($0.name).tag($0) }
            }
            if settings.voice == .mac {
                Picker("Model", selection: $settings.localVoice) {
                    ForEach(LocalVoice.allCases, id: \.self) { Text($0.name).tag($0) }
                }
            }
            if settings.voice == .fishAudio { fish }
        } footer: {
            note(footer)
        }
        .task(id: settings.hasVoiceKey && settings.voice == .fishAudio) { await readMine() }
    }

    @ViewBuilder private var fish: some View {
        if settings.hasVoiceKey {
            LabeledContent("API key") {
                HStack {
                    Text("Saved in your Keychain").foregroundStyle(.secondary)
                    Button("Remove") { remove() }
                }
            }
            HStack {
                TextField("Voice ID", text: $settings.fishVoice, prompt: Text(FishAudioVoice.defaultVoice))
                if !mine.isEmpty {
                    Menu("Yours") {
                        ForEach(mine) { voice in Button(voice.title) { settings.fishVoice = voice.id } }
                    }
                    .fixedSize()
                }
            }
        } else {
            SecureField("API key", text: $key, prompt: Text("Paste your Fish Audio key"))
                .focused($keyFocused)
                .onSubmit { save() }
                .onChange(of: keyFocused) { _, focused in
                    if !focused { save() }
                }
        }
        if let keyError { Text(keyError).foregroundStyle(.red) }
    }

    private var footer: String {
        switch settings.voice {
        case .mac:
            "Answers are spoken on this Mac. Nothing leaves it."
        case .fishAudio:
            "Each answer's text goes to Fish Audio to be spoken; your voice and the screen don't. Paste a voice's ID from fish.audio, or leave it blank for the default. Without a key, or if Fish Audio fails, this Mac speaks."
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    private func save() {
        guard !key.isEmpty else { return }
        do {
            try settings.setVoiceKey(key)
            key = ""
            keyError = nil
        } catch {
            keyError = "Couldn't save the key: \(error.localizedDescription)"
        }
    }

    private func remove() {
        do {
            try settings.removeVoiceKey()
            mine = []
            keyError = nil
        } catch {
            keyError = "Couldn't remove the key: \(error.localizedDescription)"
        }
    }

    /// Asks Fish Audio for the user's own voices, once a key is saved. Quietly nothing on
    /// failure: the ID field still works.
    private func readMine() async {
        guard settings.voice == .fishAudio, settings.hasVoiceKey, !AppDefaults.snapshotting else { return mine = [] }
        mine = (try? await settings.myFishVoices()) ?? []
    }
}
