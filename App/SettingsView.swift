import MorseCore
import MorseKeys
import MorseModels
import MorseSpeech
import SwiftUI

struct SettingsView: View {
    let model: AppModel
    let updates: Updates
    private var navigation: SettingsNavigation { MainWindow.settings }
    @State private var welcome = false
    @AppStorage("chatGPTPlanExplained", store: AppDefaults.shared) private var explained = false

    private var readyPlans: [UUID] {
        model.assistant.chatGPTIDs.filter { model.providers.profile(.chatGPT($0))?.status == .ready }
    }

    var body: some View {
        GeometryReader { space in
            let inset = Look.inset(for: space.size.width)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: Look.Space.x12) {
                    if navigation.screen != nil {
                        Button {
                            navigation.back()
                        } label: {
                            Label(navigation.previous, systemImage: "chevron.left").lineLimit(1).glassControl()
                        }
                        .buttonStyle(.plain)
                        .keyboardShortcut("[", modifiers: .command)
                        .accessibilityLabel("Back to " + navigation.previous)
                    } else {
                        Text("Settings").font(Look.barTitle).accessibilityAddTraits(.isHeader)
                    }
                }
                .padding(.horizontal, inset)
                .frame(height: Look.titleRow)
                if navigation.screen == .shortcuts {
                    PageTitle(title: "Shortcuts").padding(.horizontal, inset)
                    ShortcutsSettings(model: model)
                        .scrollContentBackground(.hidden)
                        .contentMargins(.horizontal, inset - Look.formMargin, for: .scrollContent)
                        .frame(maxWidth: Look.pageWidth + 2 * inset)
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: Look.Space.x16) {
                            page
                        }
                        .foregroundStyle(Look.ink)
                        .frame(maxWidth: Look.pageWidth, alignment: .topLeading)
                        .padding(.horizontal, inset)
                        .padding(.top, Look.Space.x8)
                        .padding(.bottom, Look.Space.x32)
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                    }
                    .id(navigation.visit)
                }
            }
        }
        .toolbar { ToolbarSteady() }
        // The sign-in row disappears as soon as the catalog replaces it. Keep the
        // first-use notice here so it survives that transition and page navigation.
        .onChange(of: readyPlans) { before, after in
            guard !explained, after.contains(where: { !before.contains($0) }) else { return }
            welcome = true
        }
        .alert("Using your ChatGPT plan", isPresented: $welcome) {
            Button("Continue") { explained = true }
        } message: {
            Text(
                "Cleanup and answers use your ChatGPT plan or credits when selected. You can manage usage in ChatGPT settings."
            )
        }
        .task {
            guard !AppDefaults.snapshotting else { return }
            await model.providers.discover()
        }
        .task(id: model.speechModels.active) { await model.library.refresh() }
    }

    @ViewBuilder private var page: some View {
        switch navigation.screen {
        case nil: ProvidersSettingsView(model: model)
        case .shortcuts: EmptyView()
        case .updates: UpdateSettings(updates: updates)
        case .local: LocalModelList(model: model)
        case .task(let task): ModelPicker(model: model, task: task)
        case .add(let task): AddProvider(model: model, task: task)
        case .connection(let item):
            ConnectionDetail(model: model, item: item) { connected in
                if let connected { navigation.connected(connected) } else { navigation.back() }
            }
        case .editor(let task, let item, let draft):
            AssistantModelField(settings: model.providers, task: task, item: item, previous: draft) { choice in
                navigation.push(.review(choice))
            }
        case .defaults(let item): DefaultsReview(model: model, item: item)
        case .review(let choice):
            if let item = choice.item { DefaultsReview(model: model, item: item, single: choice) }
        }
    }
}

private struct UpdateSettings: View {
    let updates: Updates
    @AppStorage(UpdateFeed.betaUpdatesKey, store: AppDefaults.shared) private var beta = false
    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
    }

    var body: some View {
        PageTitle(title: "Updates")
        HStack {
            Text("Morse \(version)").font(Look.body, tabular: true).textSelection(.enabled)
            Spacer()
            if updates.isAvailable {
                Button("Check for Updates…") { updates.checkNow() }.reviewButton()
            }
        }
        if updates.hasBeta && updates.isAvailable {
            Hairline()
            Toggle("Get beta updates", isOn: $beta).toggleStyle(.checkbox)
        } else if !updates.isAvailable {
            Text("This build has no update feed.").settingsNote()
        }
    }
}

/// A settings form below the window's top row, which names the page.
struct SettingsPage<Content: View>: View {
    @ViewBuilder let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        GeometryReader { space in
            let inset = Look.inset(for: space.size.width)
            content
                .scrollContentBackground(.hidden)
                .contentMargins(.horizontal, inset - Look.formMargin, for: .scrollContent)
                .frame(maxWidth: Look.pageWidth + 2 * inset, maxHeight: .infinity, alignment: .topLeading)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(.top, Look.titleRow)
        }
        .toolbar { ToolbarSteady() }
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
                    .font(Look.callout)
                    .foregroundStyle(Look.danger)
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

/// A model downloading or loading, shown in Settings and in the popover.
struct ModelProgress: View {
    let loading: SpeechModels.Loading

    var body: some View {
        switch loading.stage {
        case .downloading:
            ProgressView(value: min(1, loading.progress)) {
                Text("Downloading \(loading.model.name): \(Int(loading.progress * 100))%")
                    .font(Look.body, tabular: true)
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
