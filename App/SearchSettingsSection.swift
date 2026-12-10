import MorseModels
import SwiftUI

/// Settings → Assistant → Web search: the user's own Exa key, which the assistant's
/// `search_web` uses (docs/adr/0043-the-assistant-s-first-actions-open-an-app-set-a.md). Shown
/// only when the brain may act. Without a key, a search opens the browser instead.
struct SearchSettingsSection: View {
    @Bindable var settings: AssistantSettings
    @State private var key = ""
    @State private var keyError: String?
    @FocusState private var keyFocused: Bool

    var body: some View {
        SwiftUI.Section {
            if settings.hasSearchKey {
                LabeledContent("Exa key") {
                    HStack {
                        Text("Saved in your Keychain").foregroundStyle(.secondary)
                        Button("Remove") { remove() }
                    }
                }
            } else {
                SecureField("Exa key", text: $key, prompt: Text("Paste your Exa key"))
                    .focused($keyFocused)
                    .onSubmit { save() }
                    .onChange(of: keyFocused) { _, focused in
                        if !focused { save() }
                    }
            }
            if let keyError { Text(keyError).foregroundStyle(.red) }
        } header: {
            Text("Web search")
        } footer: {
            Text(
                "When you ask the assistant to search, only its search words go to Exa, never the screen or your voice, and it answers from the results. Without a key, the search opens in your browser."
            )
            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func save() {
        guard !key.isEmpty else { return }
        do {
            try settings.setSearchKey(key)
            key = ""
            keyError = nil
        } catch {
            keyError = "Couldn't save the key: \(error.localizedDescription)"
        }
    }

    private func remove() {
        do {
            try settings.removeSearchKey()
            keyError = nil
        } catch {
            keyError = "Couldn't remove the key: \(error.localizedDescription)"
        }
    }
}
