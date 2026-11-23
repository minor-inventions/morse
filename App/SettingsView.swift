import MorseKeys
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

    let model: AppModel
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
                case .shortcuts: ShortcutsSettings(model: model)
                case .speech: SpeechModelSettings(models: model.speechModels)
                case .words:
                    ContentUnavailableView(
                        "Words", systemImage: Section.words.symbol,
                        description: Text("Coming soon: teach Morse names and terms it gets wrong."))
                case .cleanup:
                    CleanupSettingsView(
                        settings: model.cleanup, shortcut: model.cleanupKeys.label ?? "the cleanup key",
                        dictateKey: model.dictateKeys.label ?? "Dictation")
                }
            }
            .navigationTitle(section.title)
        }
        .frame(minWidth: 560, minHeight: 340)
        .background(WindowFrameAutosave(name: "MorseSettings"))
    }
}

/// Each action's keys: one that holds or taps, or a key for each.
struct ShortcutsSettings: View {
    @Bindable var model: AppModel

    var body: some View {
        Form {
            KeysSection(
                title: "Dictation", verb: "talk", keys: $model.dictateKeys, monitor: model.keyMonitor)
            KeysSection(
                title: "Cleanup", verb: "get a cleaned-up version", keys: $model.cleanupKeys,
                monitor: model.keyMonitor)
            Section {
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    Text(
                        "A modifier like right ⌥ works on its own, and still types ⌥ characters. Hands-free: Esc cancels, and 2 minutes of silence stops it."
                    )
                    if model.dictateKeys.usesFunctionKey || model.cleanupKeys.usesFunctionKey {
                        Text(
                            "To stop macOS using 🌐 Fn too, set \"Press 🌐 key to\" to \"Do Nothing\" in System Settings → Keyboard."
                        )
                    }
                }
                .font(.callout)
                .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

/// One action's keys: a single key, or separate hold and tap keys.
struct KeysSection: View {
    let title: String
    /// What holding the key does: "talk".
    let verb: String
    @Binding var keys: KeyBindings
    let monitor: KeyMonitor

    var body: some View {
        Section {
            Picker("Keys", selection: separate) {
                Text("One key").tag(false)
                Text("Separate keys for hold and tap").tag(true)
            }
            if keys.separate {
                LabeledContent("Hold") {
                    ShortcutField(shortcut: $keys.hold, monitor: monitor)
                }
                LabeledContent("Tap to start and stop") {
                    ShortcutField(shortcut: $keys.tap, monitor: monitor)
                }
            } else {
                LabeledContent("Key") {
                    ShortcutField(shortcut: $keys.one, monitor: monitor)
                }
            }
        } header: {
            Text(title)
        } footer: {
            Text(
                keys.separate
                    ? "Hold one key to \(verb) until you let go. Tap the other to start hands-free, and tap it again to finish."
                    : "Hold the key to \(verb) until you let go. Or tap it to start hands-free, and tap it again to finish."
            )
            .font(.callout)
            .foregroundStyle(.secondary)
        }
    }

    /// Switching to two keys starts with the one key as the hold key, so
    /// the action keeps working while the tap key is set.
    private var separate: Binding<Bool> {
        Binding(
            get: { keys.separate },
            set: { separate in
                if separate && keys.hold == nil { keys.hold = keys.one }
                keys.separate = separate
            })
    }
}

/// A button that shows a shortcut and records a new one: a combination like
/// ⌃⇧D, or a modifier pressed and released on its own, like right ⌥.
struct ShortcutField: View {
    @Binding var shortcut: Shortcut?
    let monitor: KeyMonitor
    @State private var recording = false
    @State private var events: Any?
    @State private var modifiers = ModifierKey.allCases.map(LoneKey.init)

    var body: some View {
        Button {
            recording ? stop() : start()
        } label: {
            Text(recording ? "Press a shortcut or a modifier…" : shortcut?.label ?? "Click to set")
                .frame(minWidth: 180)
        }
        .onDisappear(perform: stop)
        // Switching to another app mid-recording would leave dictation paused.
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in stop() }
    }

    /// The field recording now, if any: starting another one stops it.
    @MainActor private static var stopCurrent: (() -> Void)?

    private func start() {
        Self.stopCurrent?()
        Self.stopCurrent = stop
        recording = true
        monitor.paused = true
        modifiers = ModifierKey.allCases.map(LoneKey.init)
        events = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { event in
            record(event) ? nil : event
        }
    }

    private func stop() {
        guard recording else { return }
        recording = false
        Self.stopCurrent = nil
        monitor.paused = false
        if let events { NSEvent.removeMonitor(events) }
        events = nil
    }

    /// Whether the event was used up while recording.
    private func record(_ event: NSEvent) -> Bool {
        if event.type == .keyDown {
            for index in modifiers.indices { modifiers[index].otherInput() }
            if event.keyCode == 53 && Modifiers(event.modifierFlags).isEmpty {
                stop()  // Esc: keep what was there
            } else if let combo = Shortcut(key: event.keyCode, flags: event.modifierFlags) {
                shortcut = combo
                stop()
            } else {
                NSSound.beep()  // a plain letter would make that letter untypeable
            }
            return true
        }
        let held = ModifierKey.held(in: event.modifierFlags)
        for index in modifiers.indices where modifiers[index].modifiers(held) == .released {
            shortcut = .modifier(modifiers[index].key)
            stop()
        }
        return false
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

/// Which model cleans up what you say with the cleanup key, and its key. Nothing is
/// picked until the user picks it.
struct CleanupSettingsView: View {
    @Bindable var settings: CleanupSettings
    /// The cleanup and dictation shortcuts, as shown: "⌥⇧Space".
    let shortcut: String
    let dictateKey: String
    @State private var key = ""
    @State private var keyError: String?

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
                                Button("Remove") { save("") }
                            }
                        }
                    } else {
                        SecureField(
                            "API key", text: $key,
                            prompt: Text(settings.needsKey ? "Paste your key" : "Not needed for this server")
                        )
                        .onSubmit { save(key) }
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
        .onChange(of: settings.provider) { clearKeyField() }
        .onChange(of: settings.baseURL) { clearKeyField() }
    }

    private var footer: some View {
        Text(
            settings.provider == nil
                ? "Use \(shortcut) to get what you said with grammar fixed and repeats cut, nothing added. Pick a provider and add your own key to turn it on. Until then \(shortcut) pastes exactly what you said."
                : "Only what you say with \(shortcut) is sent, as text, only to \(settings.destination). \(dictateKey) never leaves your Mac."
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

    private func save(_ text: String) {
        do {
            try settings.setKey(text)
            clearKeyField()
        } catch {
            keyError = "Couldn't save the key in your Keychain: \(error)"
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
