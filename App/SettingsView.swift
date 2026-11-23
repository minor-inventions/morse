import KeyboardShortcuts
import MorseModels
import MorseSpeech
import SwiftUI

/// Morse's Settings window: a sidebar of sections, like System Settings.
struct SettingsView: View {
    enum Section: String, CaseIterable, Identifiable {
        case shortcuts, speech, words, cleanup
        var id: Self { self }

        var title: String {
            switch self {
            case .shortcuts: "Shortcuts"
            case .speech: "Speech"
            case .words: "Words"
            case .cleanup: "Cleanup"
            }
        }

        var symbol: String {
            switch self {
            case .shortcuts: "keyboard"
            case .speech: "waveform"
            case .words: "character.book.closed"
            case .cleanup: "wand.and.stars"
            }
        }
    }

    let speechModels: SpeechModels
    let cleanup: CleanupSettings
    @AppStorage("settingsSection") private var section = Section.shortcuts

    var body: some View {
        NavigationSplitView {
            List(Section.allCases, selection: Binding($section)) { section in
                Label(section.title, systemImage: section.symbol)
            }
            .toolbar(removing: .sidebarToggle)
        } detail: {
            Group {
                switch section {
                case .shortcuts: ShortcutsSettings()
                case .speech: SpeechModelSettings(models: speechModels)
                case .words:
                    ContentUnavailableView(
                        "Words", systemImage: Section.words.symbol,
                        description: Text("Coming soon: teach Morse names and terms it gets wrong."))
                case .cleanup: CleanupSettingsView(settings: cleanup)
                }
            }
            .navigationTitle(section.title)
        }
        .frame(minWidth: 560, minHeight: 340)
        .background(WindowFrameAutosave(name: "MorseSettings"))
    }
}

/// The current shortcuts. Changing them comes next (#13).
struct ShortcutsSettings: View {
    var body: some View {
        Form {
            ForEach([(KeyboardShortcuts.Name.dictate, "Dictate"), (.cleanup, "Clean up")], id: \.1) { name, label in
                LabeledContent(label) {
                    Text(KeyboardShortcuts.getShortcut(for: name).map { "Hold \($0.description)" } ?? "Not set")
                }
            }
        }
        .formStyle(.grouped)
    }
}

struct SpeechModelSettings: View {
    let models: SpeechModels

    var body: some View {
        Form {
            Picker("Speech model", selection: choice) {
                ForEach(SpeechModel.all) { model in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(model.name)
                        Text("\(model.purpose) About \(model.megabytes) MB.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 2)
                    .tag(model)
                }
            }
            .pickerStyle(.radioGroup)
            .labelsHidden()

            if let loading = models.loading {
                ModelProgress(loading: loading)
            }
            if let failure = models.failure {
                Text(failure).foregroundStyle(.red)
            }
        }
        .formStyle(.grouped)
    }

    private var choice: Binding<SpeechModel> {
        Binding(get: { models.chosen }, set: { model in Task { await models.choose(model) } })
    }
}

/// Which model cleans up what you say on ⌥⇧Space, and its key. Nothing is
/// picked until the user picks it.
struct CleanupSettingsView: View {
    @Bindable var settings: CleanupSettings
    @State private var key = ""
    @State private var keyError: String?
    @FocusState private var keyFocused: Bool

    var body: some View {
        Form {
            SwiftUI.Section {
                Picker("Provider", selection: $settings.provider) {
                    Text("None").tag(CleanupProvider?.none)
                    ForEach(CleanupProvider.allCases) { Text($0.name).tag(Optional($0)) }
                }
                switch settings.provider {
                case .anthropic:
                    Picker("Model", selection: $settings.anthropicModel) {
                        ForEach(CleanupModel.suggested(for: .anthropic)) { model in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(model.name)
                                Text(model.purpose).font(.caption).foregroundStyle(.secondary)
                            }
                            .padding(.vertical, 2)
                            .tag(Optional(model.id))
                        }
                    }
                    .pickerStyle(.radioGroup)
                case .openAICompatible:
                    TextField("Server", text: $settings.baseURL, prompt: Text("https://…/v1"))
                    TextField("Model", text: $settings.openAIModel, prompt: Text("Model name"))
                    Text(serverHelp)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                case nil:
                    EmptyView()
                }
            }

            if settings.provider != nil {
                SwiftUI.Section {
                    if settings.hasKey {
                        LabeledContent("API key") {
                            HStack {
                                Text("Saved in your Keychain").foregroundStyle(.secondary)
                                Button("Remove") { remove() }
                            }
                        }
                    } else {
                        SecureField(
                            "API key", text: $key,
                            prompt: Text(settings.needsKey ? "Paste your key" : "Not needed for this server")
                        )
                        .focused($keyFocused)
                        .onSubmit { save(key) }
                        // A typed key is saved when you click elsewhere, too,
                        // so it can't be lost by forgetting Save Key.
                        .onChange(of: keyFocused) { _, focused in
                            if !focused { save(key) }
                        }
                        HStack {
                            Spacer()
                            Button("Save Key") { save(key) }.disabled(key.isEmpty)
                        }
                    }
                    if let keyError {
                        Text(keyError).foregroundStyle(.red)
                    }
                } footer: {
                    footer
                }
            } else {
                SwiftUI.Section {
                } footer: {
                    footer
                }
            }
        }
        .formStyle(.grouped)
        // Closing the window or switching section saves a typed key too.
        .onDisappear { save(key) }
        .onChange(of: settings.provider) { clearKeyField() }
        .onChange(of: settings.baseURL) { clearKeyField() }
    }

    private var footer: some View {
        Text(
            settings.provider == nil
                ? "Hold ⌥⇧Space to get what you said with grammar fixed and repeats cut, nothing added. Pick a provider and add your own key to turn it on. Until then ⌥⇧Space pastes exactly what you said."
                : "Only what you say while holding ⌥⇧Space is sent, as text, only to \(settings.destination). ⌥Space never leaves your Mac."
        )
        .font(.caption)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var serverHelp: String {
        let openAI = CleanupModel.suggested(for: .openAICompatible).map(\.id).joined(separator: ", ")
        return
            "OpenAI: https://api.openai.com/v1 (models: \(openAI)). OpenRouter: https://openrouter.ai/api/v1. Ollama on this Mac: http://localhost:11434/v1 with a model you've pulled. Addresses other than this Mac must start with https."
    }

    private func clearKeyField() {
        key = ""
        keyError = nil
    }

    /// Saves a typed key. Blank does nothing, so leaving the field empty is safe.
    private func save(_ text: String) {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        do {
            try settings.setKey(text)
            clearKeyField()
        } catch {
            keyError = "Couldn't save the key in your Keychain: \(error)"
        }
    }

    private func remove() {
        do {
            try settings.removeKey()
            clearKeyField()
        } catch {
            keyError = "Couldn't remove the key from your Keychain: \(error)"
        }
    }
}

/// A model downloading or loading, shown in Settings and in the popover.
struct ModelProgress: View {
    let loading: SpeechModels.Loading

    var body: some View {
        if loading.progress > 0 && loading.progress < 1 {
            ProgressView(value: loading.progress) {
                Text("Downloading \(loading.model.name): \(Int(loading.progress * 100))%")
            }
        } else {
            ProgressView {
                Text("Loading \(loading.model.name)…")
            }
            .progressViewStyle(.linear)
        }
    }
}

/// Opens Settings in front of whatever app you're in. Morse has no Dock icon,
/// so macOS leaves a newly opened window behind the active app unless Morse
/// activates and orders it front itself.
///
/// It's a plain `Window` scene, not SwiftUI's `Settings` scene: that one makes
/// a fixed-size window, and Settings should be resizable and keep its size.
@MainActor
enum SettingsWindow {
    static let id = "settings"

    static func open(with openWindow: OpenWindowAction) {
        NSApplication.shared.activate()
        openWindow(id: id)
        Task {
            try? await Task.sleep(for: .milliseconds(100))
            guard let window else { return }
            window.makeKeyAndOrderFront(nil)
            window.orderFrontRegardless()
            NSApplication.shared.activate()
        }
    }

    static var window: NSWindow? {
        NSApp.windows.first { $0.isVisible && $0.identifier?.rawValue.hasPrefix(id) == true }
    }
}
/// Makes the hosting window remember its size and position between openings.
private struct WindowFrameAutosave: NSViewRepresentable {
    let name: String

    func makeNSView(context: Context) -> NSView { NSView() }

    func updateNSView(_ view: NSView, context: Context) {
        DispatchQueue.main.async {
            guard let window = view.window, window.frameAutosaveName != name else { return }
            window.setFrameAutosaveName(name)
        }
    }
}
