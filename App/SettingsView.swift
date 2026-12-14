import MorseCore
import MorseKeys
import MorseModels
import MorseSpeech
import SwiftUI

/// The window and each split column get separate top safe areas from SwiftUI.
struct SettingsView: View {
    let model: AppModel
    @AppStorage("settingsSection", store: AppDefaults.shared) private var section = Section.home
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        Group {
            if model.setupOpen {
                SetupView(model: model)
            } else {
                settings
            }
        }
        .frame(minWidth: 560, minHeight: 340)
        .ignoresSafeArea(.container, edges: .top)
        .toolbarBackground(.hidden, for: .windowToolbar)
        .background(SettingsWindowStyle())
    }

    /// The sidebar's selection, timed from click to drawn (`ClickTiming`).
    private var timedSection: Binding<Section> {
        Binding(
            get: { section },
            set: { new in
                if new != section { ClickTiming.start("section " + new.rawValue) }
                section = new
            })
    }

    private var settings: some View {
        // Read the window's contrast before the split view creates its own sidebar environment.
        let opaque = reduceTransparency || contrast == .increased
        return NavigationSplitView {
            SettingsSidebar(section: timedSection)
                .toolbar(removing: .sidebarToggle)
                .background(Look.paper.opacity(opaque ? 1 : 0.32))
                .ignoresSafeArea(.container, edges: .top)
                .navigationSplitViewColumnWidth(min: 168, ideal: 196, max: 260)
        } detail: {
            Group {
                switch section {
                case .home: HomeView(model: model, scope: .dictations)
                case .questions: HomeView(model: model, scope: .questions) { section = .assistant }
                case .shortcuts: SettingsPage(section.title) { ShortcutsSettings(model: model) }
                case .speech: SettingsPage(section.title) { SpeechModelSettings(models: model.speechModels) }
                case .words: SettingsPage(section.title) { WordsSettings() }
                case .providers: ProvidersSettingsView(model: model)
                case .cleanup:
                    SettingsPage(section.title) { CleanupSettingsView(model: model) { section = .providers } }
                case .assistant:
                    SettingsPage(section.title) {
                        AssistantSettingsView(model: model, settings: model.assistant) { section = .providers }
                    }
                }
            }
            .ignoresSafeArea(.container, edges: .top)
            .navigationTitle(section.title)
            .toolbar(removing: .title)
        }
    }
}

/// Keep settings forms aligned with the History header.
private struct SettingsPage<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        GeometryReader { space in
            let inset = Look.inset(for: space.size.width)
            VStack(alignment: .leading, spacing: 0) {
                PageTitle(title: title)
                    .padding(.horizontal, inset)
                    .padding(.top, Look.headerTop)
                content
                    .scrollContentBackground(.hidden)
                    .contentMargins(.horizontal, inset - Look.formMargin, for: .scrollContent)
                    .frame(maxWidth: Look.pageWidth + 2 * inset, maxHeight: .infinity, alignment: .topLeading)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .background(Look.surface)
    }
}

/// A button that shows a shortcut and records a new one: a combination like
/// ⌃⇧D, or a modifier pressed and released on its own, like right ⌥.
struct ShortcutField: View {
    @Binding var shortcut: Shortcut?
    let monitor: KeyMonitor
    /// Why a new shortcut can't be used (the other action's key, one of macOS's), or nil.
    var refuse: (Shortcut) -> String? = { _ in nil }
    /// Settings lines the fields up; the setup screen's narrow page doesn't.
    var minWidth: CGFloat? = 180
    @State private var refusal: String?
    @State private var recording = false
    @State private var events: Any?
    @State private var modifiers = ModifierKey.allCases.map(LoneKey.init)

    var body: some View {
        VStack(alignment: .trailing, spacing: 4) {
            Button {
                recording ? stop() : start()
            } label: {
                Text(
                    recording
                        ? "Press a shortcut or a modifier…"
                        : shortcut?.label ?? "Click to set"
                )
                .frame(minWidth: minWidth)
            }
            if let refusal {
                Text(refusal)
                    .font(.callout)
                    .foregroundStyle(.red)
                    .accessibilityAddTraits(.updatesFrequently)
            }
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
                set(combo)
            } else {
                NSSound.beep()  // a plain letter would make that letter untypeable
            }
            return true
        }
        let held = ModifierKey.held(in: event.modifierFlags)
        for index in modifiers.indices where modifiers[index].modifiers(held) == .released {
            set(.modifier(modifiers[index].key))
        }
        return false
    }

    /// Keeps `new`, or refuses it with a beep and one line for a few seconds.
    private func set(_ new: Shortcut) {
        stop()
        guard let why = refuse(new) else {
            refusal = nil
            shortcut = new
            return
        }
        NSSound.beep()
        refusal = why
        NSAccessibility.post(
            element: NSApp as Any, notification: .announcementRequested,
            userInfo: [.announcement: why, .priority: NSAccessibilityPriorityLevel.high.rawValue])
        Task {
            try? await Task.sleep(for: .seconds(4))
            if refusal == why { refusal = nil }
        }
    }
}

struct SpeechModelSettings: View {
    let models: SpeechModels

    var body: some View {
        Form {
            Picker("Speech model", selection: choice) {
                ForEach(SpeechModel.all) { model in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(model.name).font(.headline)
                        Text("\(model.purpose) About \(model.megabytes) MB.")
                            .font(.callout)
                            .foregroundStyle(Look.quiet)
                    }
                    .padding(.vertical, 6)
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

struct CleanupSettingsView: View {
    @State private var review: SelectionReview?
    let model: AppModel
    let open: () -> Void

    var body: some View {
        Form {
            SwiftUI.Section {
                Toggle(
                    "Clean up what I say",
                    isOn: Binding(
                        get: { model.cleanup.enabled },
                        set: { enabled in
                            if !enabled {
                                model.cleanup.enabled = false
                            } else if let provider = model.cleanup.provider, model.providers.canUse(provider),
                                !model.cleanup.model.isEmpty
                            {
                                review = SelectionReview(
                                    .cleanup(provider, model.cleanup.model, model.cleanup.address), model: model)
                            } else {
                                open()
                            }
                        }))
                ProviderSummary(model: model, task: .cleanup, open: open)
            } footer: {
                Text(
                    "When on, dictations with fillers, repeats or corrections go to the provider you chose. Morse pastes everything else right away without sending it."
                ).settingsNote()
            }
            if model.cleanup.enabled, let note = model.cleanup.provider?.note {
                Text(note).settingsNote()
            }
        }
        .formStyle(.grouped)
        .alert(
            review?.title ?? "",
            isPresented: Binding(
                get: { review != nil }, set: { if !$0 { review = nil } }
            ), presenting: review
        ) { proposed in
            Button("Turn on Cleanup") {
                if proposed != SelectionReview(proposed.choice, model: model) || !model.apply(proposed.choice) {
                    open()
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text($0.message)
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
