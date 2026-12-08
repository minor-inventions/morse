import MorseKeys
import MorseModels
import MorseSpeech
import SwiftUI

/// The Morse window: Home (what you said), then the settings, in a sidebar like System Settings.
struct SettingsView: View {
    enum Section: String, CaseIterable, Identifiable {
        // "shortcuts" is the saved name of the Keys page: kept, so the window reopens there.
        case home, shortcuts, speech, words, cleanup
        var id: Self { self }

        var title: String {
            switch self {
            case .home: "Home"
            case .shortcuts: "Keys"
            case .speech: "Speech"
            case .words: "Words"
            case .cleanup: "Cleanup"
            }
        }

        var symbol: String {
            switch self {
            case .home: "house"
            case .shortcuts: "keyboard"
            case .speech: "waveform"
            case .words: "character.book.closed"
            case .cleanup: "wand.and.stars"
            }
        }
    }

    let model: AppModel
    @AppStorage("settingsSection", store: AppDefaults.shared) private var section = Section.home

    var body: some View {
        Group {
            if model.setupOpen {
                SetupView(model: model)
            } else {
                settings
            }
        }
        .frame(minWidth: 560, minHeight: 340)
        .background(WindowFrameAutosave(name: "MorseSettings"))
    }

    private var settings: some View {
        NavigationSplitView {
            List(Section.allCases, selection: Binding($section)) { section in
                Label(section.title, systemImage: section.symbol)
            }
            .toolbar(removing: .sidebarToggle)
            .scrollContentBackground(.hidden)
            .background(Look.paper2)
        } detail: {
            Group {
                switch section {
                case .home: HomeView(model: model)
                case .shortcuts: SettingsPage(section.title) { ShortcutsSettings(model: model) }
                case .speech: SettingsPage(section.title) { SpeechModelSettings(models: model.speechModels) }
                case .words: SettingsPage(section.title) { WordsSettings() }
                case .cleanup: SettingsPage(section.title) { CleanupSettingsView(settings: model.cleanup) }
                }
            }
            .navigationTitle(section.title)
            // Every page has its own heading.
            .toolbar(removing: .title)
        }
    }
}

/// A settings page in Morse's look: its heading where Home's is, then the page's
/// own form on the window's paper. The controls stay the Mac's own.
private struct SettingsPage<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .font(Look.display)
                .tracking(Look.displayTracking)
                .foregroundStyle(Look.ink)
                .accessibilityAddTraits(.isHeader)
                .padding(.horizontal, Look.pageInset)
                .padding(.top, Look.pageTop)
            // A grouped form centers itself in whatever width it gets: give it only the
            // page's width, from the left edge, so it can't drift right.
            content
                .scrollContentBackground(.hidden)
                .contentMargins(.horizontal, Look.pageInset - Look.formMargin, for: .scrollContent)
                .frame(maxWidth: Look.pageWidth + 2 * Look.pageInset, maxHeight: .infinity, alignment: .topLeading)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Look.paper)
    }
}

/// The dictation keys: one that holds or taps, or a key for each.
struct ShortcutsSettings: View {
    @Bindable var model: AppModel

    var body: some View {
        Form {
            Section {
                Picker("Keys", selection: separate) {
                    Text("One key").tag(false)
                    Text("Separate keys for hold and tap").tag(true)
                }
                if model.keys.separate {
                    LabeledContent("Hold to talk") {
                        ShortcutField(shortcut: $model.keys.hold, monitor: model.keyMonitor)
                    }
                    LabeledContent("Tap to start and stop") {
                        ShortcutField(shortcut: $model.keys.tap, monitor: model.keyMonitor)
                    }
                } else {
                    LabeledContent("Dictate") {
                        ShortcutField(shortcut: $model.keys.one, monitor: model.keyMonitor)
                    }
                }
            } header: {
                Text("Dictation")
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    Text(
                        model.keys.separate
                            ? "Hold one key to talk until you let go. Tap the other to talk hands-free until you tap it again."
                            : "Hold the key to talk until you let go. Tap it to talk hands-free until you tap it again."
                    )
                    Text(
                        "A modifier like right ⌥ works on its own, and still types ⌥ characters. Hands-free: Esc cancels, and 2 minutes of silence stops it."
                    )
                    if model.keys.usesFunctionKey {
                        Text(
                            "To stop macOS using 🌐 Fn too, set \"Press 🌐 key to\" to \"Do Nothing\" in System Settings → Keyboard."
                        )
                    }
                }
                .font(.callout)
                .foregroundStyle(.secondary)
            }
            pasteAgain
        }
        .formStyle(.grouped)
    }

    /// Pastes the last dictation again: a combination, or off.
    private var pasteAgain: some View {
        Section {
            LabeledContent("Paste last dictation") {
                HStack {
                    ShortcutField(shortcut: $model.pasteLastKey, monitor: model.keyMonitor, allowsLone: false)
                    if model.pasteLastKey != nil {
                        Button("Turn Off") { model.pasteLastKey = nil }
                    }
                }
            }
        } footer: {
            Text("Pastes what you last said again, for when it went to the wrong window. Kept in memory only.")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }

    /// Switching to two keys starts with the one key as the hold key, so
    /// dictation keeps working while the tap key is set.
    private var separate: Binding<Bool> {
        Binding(
            get: { model.keys.separate },
            set: { separate in
                if separate && model.keys.hold == nil { model.keys.hold = model.keys.one }
                model.keys.separate = separate
            })
    }
}

/// A button that shows a shortcut and records a new one: a combination like
/// ⌃⇧D, or a modifier pressed and released on its own, like right ⌥.
struct ShortcutField: View {
    @Binding var shortcut: Shortcut?
    let monitor: KeyMonitor
    /// Settings lines the fields up; the setup screen's narrow page doesn't.
    var minWidth: CGFloat? = 180
    /// Whether a modifier on its own can be set. Not for keys that are system hotkeys only.
    var allowsLone = true
    @State private var recording = false
    @State private var events: Any?
    @State private var modifiers = ModifierKey.allCases.map(LoneKey.init)

    var body: some View {
        Button {
            recording ? stop() : start()
        } label: {
            Text(
                recording
                    ? (allowsLone ? "Press a shortcut or a modifier…" : "Press a shortcut…")
                    : shortcut?.label ?? "Click to set"
            )
            .frame(minWidth: minWidth)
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
            for index in modifiers.indices { _ = modifiers[index].otherInput() }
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
        for index in modifiers.indices where allowsLone && modifiers[index].modifiers(held) == .released {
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

/// Which model cleans up what you say, and its key. Nothing is
/// picked until the user picks it.
struct CleanupSettingsView: View {
    @Bindable var settings: CleanupSettings
    @State private var key = ""
    @State private var keyError: String?
    @FocusState private var keyFocused: Bool

    var body: some View {
        Form {
            SwiftUI.Section {
                Toggle("Clean up what I say", isOn: $settings.enabled)
            } footer: {
                Text(
                    "Fixes grammar and cuts repeats, nothing added. When on, a dictation with fillers, repeats or corrections is sent to the provider you pick below, which adds a moment. Anything else is pasted right away and not sent."
                )
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }

            Group {
                cleanupChoices
            }
            .disabled(!settings.enabled)
        }
        .formStyle(.grouped)
        // Closing the window or switching section saves a typed key too.
        .onDisappear { save(key) }
        .onChange(of: settings.provider) { clearKeyField() }
        .onChange(of: settings.address) { clearKeyField() }
    }

    /// Provider, model and key: used only while the switch is on.
    @ViewBuilder private var cleanupChoices: some View {
        SwiftUI.Section {
            Picker("Provider", selection: $settings.provider) {
                Text("None").tag(CleanupProvider?.none)
                ForEach(CleanupProvider.all) { Text($0.name).tag(Optional($0)) }
            }
            if let provider = settings.provider {
                if let note = provider.note {
                    Text(note)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if provider.editableAddress {
                    TextField("Server", text: $settings.address, prompt: Text("https://…/v1"))
                }
                modelChoice(provider)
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
        }
    }

    private var footer: some View {
        Text("Your words go only to \(settings.destination), as text. Nothing else is sent.")
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// Anthropic's listed models as a list to pick from; everyone else takes
    /// any model name, with the listed ones a click away.
    @ViewBuilder private func modelChoice(_ provider: CleanupProvider) -> some View {
        if provider.api == .anthropicMessages {
            Picker("Model", selection: pickedModel) {
                ForEach(provider.models) { model in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(model.name)
                        Text(model.purpose).font(.caption).foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 2)
                    .tag(Optional(model.id))
                }
            }
            .pickerStyle(.radioGroup)
        } else {
            HStack {
                TextField("Model", text: $settings.model, prompt: Text(provider.modelPrompt))
                if !provider.models.isEmpty {
                    Menu("Suggested") {
                        ForEach(provider.models) { model in
                            Button("\(model.name): \(model.purpose)") { settings.model = model.id }
                        }
                    }
                    .fixedSize()
                }
            }
        }
    }

    /// The listed model, or nil (no row selected) until one is picked.
    private var pickedModel: Binding<String?> {
        Binding(get: { settings.model.isEmpty ? nil : settings.model }, set: { settings.model = $0 ?? "" })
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
        switch loading.stage {
        case .downloading:
            ProgressView(value: min(1, loading.progress)) {
                Text("Downloading \(loading.model.name): \(Int(loading.progress * 100))%")
            }
        case .preparing:
            ProgressView(value: min(1, loading.progress)) {
                Text("Preparing \(loading.model.name)…")
            }
        case .opening:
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

    /// Opens the window on `section`, or where it was last left.
    static func open(with openWindow: OpenWindowAction, at section: SettingsView.Section? = nil) {
        if let section { AppDefaults.shared.set(section.rawValue, forKey: "settingsSection") }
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
            // A snapshot run resizes the window: keep that out of the user's saved frame.
            guard !AppDefaults.snapshotting else { return }
            guard let window = view.window, window.frameAutosaveName != name else { return }
            window.setFrameAutosaveName(name)
        }
    }
}
