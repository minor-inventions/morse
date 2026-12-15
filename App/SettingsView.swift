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
                PageBar(
                    title: navigation.screen?.title ?? MainView.Page.settings.title,
                    compact: inset == Look.formMargin, navigation: navigation.screen == nil ? nil : navigation
                ) { EmptyView() }
                .frame(maxWidth: Look.formWidth, alignment: .leading)
                .padding(.horizontal, inset)
                content(inset: inset, short: space.size.height < Look.settingsHeight)
                    .id(navigation.visit)
            }
            .foregroundStyle(Look.ink)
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

    @ViewBuilder private func content(inset: CGFloat, short: Bool) -> some View {
        switch navigation.screen {
        case .shortcuts:
            ShortcutsSettings(model: model).pageForm(inset: inset)
        case .defaults(let item):
            DefaultsReview(model: model, item: item)
                .frame(maxWidth: Look.formWidth).padding(.horizontal, inset)
        case .review(let choice):
            if let item = choice.item {
                DefaultsReview(model: model, item: item, single: choice)
                    .frame(maxWidth: Look.formWidth).padding(.horizontal, inset)
            }
        default:
            ScrollView {
                VStack(alignment: .leading, spacing: navigation.screen == nil ? Look.Space.x24 : Look.Space.x16) {
                    if let screen = navigation.screen {
                        detail(screen)
                    } else {
                        ProvidersSettingsView(model: model, short: short)
                    }
                }
                .frame(maxWidth: Look.formWidth, alignment: .topLeading)
                .padding(.horizontal, inset)
                .padding(.bottom, Look.Space.x32)
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
        }
    }

    @ViewBuilder private func detail(_ screen: SettingsNavigation.Screen) -> some View {
        switch screen {
        case .shortcuts, .defaults, .review: EmptyView()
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
        }
    }
}

private struct UpdateSettings: View {
    let updates: Updates
    @AppStorage(UpdateFeed.betaUpdatesKey, store: AppDefaults.shared) private var beta = false
    var body: some View {
        HStack {
            Text(SettingsView.version).font(Look.body, tabular: true).textSelection(.enabled)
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

extension SettingsView {
    static var version: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        return "Morse " + version
    }
}

extension View {
    func pageForm(inset: CGFloat) -> some View {
        scrollContentBackground(.hidden)
            .contentMargins(.horizontal, inset - Look.formMargin, for: .scrollContent)
            .frame(maxWidth: Look.formWidth + 2 * inset, maxHeight: .infinity, alignment: .topLeading)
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
    var minWidth: CGFloat? = Look.shortcutWidth
    struct Quick {
        let action: Action
        let title: String
        let options: () -> Void
    }
    var quick: Quick?
    @Environment(\.isEnabled) private var isEnabled
    @State private var refusal: String?
    @State private var recording = false
    @State private var events: Any?
    @State private var modifiers = ModifierKey.allCases.map(LoneKey.init)

    var body: some View {
        VStack(alignment: .leading, spacing: Look.Space.x4) {
            let label = recording ? "Press keys…" : shortcut?.label ?? "Click to set"
            if let quick {
                HStack(spacing: 0) {
                    Button {
                        recording ? stop() : start()
                    } label: {
                        Text(label)
                            .lineLimit(1)
                            .padding(.horizontal, Look.Space.x8)
                            .frame(minHeight: Look.Space.x24)
                            .contentShape(.rect)
                    }
                    .accessibilityLabel("Record " + quick.title)
                    .accessibilityValue(label)
                    .help(recording ? "Press a shortcut or Escape to cancel" : "Click to record " + quick.title)
                    VerticalHairline().frame(height: Look.Space.x12)
                    suggestions(quick)
                }
                .buttonStyle(.plain)
                .modifier(KeySurface())
            } else {
                Button {
                    recording ? stop() : start()
                } label: {
                    Text(label).frame(minWidth: minWidth)
                }
            }
            if let refusal {
                Text(refusal)
                    .font(Look.callout)
                    .foregroundStyle(Look.danger)
                    .accessibilityAddTraits(.updatesFrequently)
            }
        }
        .onDisappear(perform: stop)
        .onChange(of: isEnabled) { if !isEnabled { stop() } }
        // Switching to another app mid-recording would leave dictation paused.
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in stop() }
    }

    private func suggestions(_ quick: Quick) -> some View {
        Menu {
            let available = quick.action.suggestions(except: shortcut) { refuse($0) == nil }
            if !available.isEmpty {
                Section("Suggested shortcuts") {
                    ForEach(available, id: \.self) { key in
                        Button(key.label) { set(key) }
                    }
                }
                Divider()
            }
            Button("Record shortcut…") { start() }
            Button("Hold and tap settings…") {
                Self.stopCurrent?()
                quick.options()
            }
        } label: {
            Image(systemName: "chevron.down").font(Look.caption)
                .frame(width: Look.Space.x24, height: Look.Space.x24)
                .contentShape(.rect)
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .accessibilityLabel("Suggestions for " + quick.title)
        .help("Choose a shortcut or set separate hold and tap keys")
    }

    /// The field recording now, if any: starting another one stops it.
    @MainActor private static var stopCurrent: (() -> Void)?

    private func start() {
        Self.stopCurrent?()
        Self.stopCurrent = stop
        refusal = nil
        recording = true
        monitor.paused = true
        modifiers = ModifierKey.allCases.map(LoneKey.init)
        // Clicking out of a keycap must also release the global shortcuts, even
        // when the next control is in this window and it never resigns key.
        let mask: NSEvent.EventTypeMask = [.keyDown, .flagsChanged, .leftMouseDown, .rightMouseDown, .otherMouseDown]
        events = NSEvent.addLocalMonitorForEvents(matching: mask) { event in
            guard event.type == .keyDown || event.type == .flagsChanged else {
                stop()
                return event
            }
            return record(event) ? nil : event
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
                explain("Add ⌃, ⌥ or ⌘ to that key.")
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
        Self.stopCurrent?()
        guard let why = refuse(new) else {
            refusal = nil
            shortcut = new
            return
        }
        explain(why)
    }

    private func explain(_ why: String) {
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
