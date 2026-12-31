import MorseAudio
import MorseMeetings
import MorseModels
import MorseShell
import MorseSpeech
import SwiftUI

struct SettingsOverview: View {
    let model: AppModel
    let updates: Updates
    @AppStorage(PillPosition.key, store: AppDefaults.shared) private var position = PillPosition.automatic
    @FocusState private var setupFocused: Bool
    private var settings: ProviderSettings { model.providers }
    private var navigation: SettingsNavigation { MainWindow.settings }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Features").font(Look.section).accessibilityAddTraits(.isHeader)
            feature(
                SettingsNavigation.Screen.dictation.title, detail: dictationDetail, status: dictationStatus,
                page: .dictation)
            feature(
                "Meetings", detail: meetingsDetail,
                status: model.meetings.notes.startMode.rawValue, page: .meetings)
            feature(
                "Search this Mac", detail: "Apps, files, photos and recordings",
                status: model.localFiles.enabled ? "On" : model.localFiles.configured ? "Off" : "Set up", page: .search)
        }
        general
        connections
        if let active = model.library.active {
            Button {
                navigation.push(.local)
            } label: {
                Label("Downloading " + active.name, systemImage: "arrow.down.circle")
            }.settingsLink()
        }
        if let failure = model.speechModels.failure { Text(failure).settingsNote() }
    }

    private var dictationDetail: String {
        guard model.cleanup.enabled else { return "Automatic polishing is off" }
        return "Polishing with " + settings.title(model.cleanup.source)
    }

    private var meetingsDetail: String {
        if let issue = settings.problem(for: .summaries) { return "Summaries: " + issue }
        let choice = model.current(.summaries)
        return choice == .summary(.onThisMac)
            ? "Summaries on this Mac" : "Summaries with " + settings.label(choice)
    }

    private var dictationStatus: String {
        if !model.dictationEnabled { return "Off" }
        if let issue = settings.problem(for: .cleanup) { return issue }
        return model.cleanup.enabled && model.cleanup.source != .onDevice ? "On" : "On this Mac"
    }

    private func feature(_ title: String, detail: String, status: String, page: SettingsNavigation.Screen) -> some View
    {
        SettingsRow {
            navigation.push(page)
        } label: {
            VStack(alignment: .leading, spacing: Look.Space.x4) {
                Text(title).font(Look.rowTitle)
                Text(detail).font(Look.callout).foregroundStyle(Look.windowHint)
            }.padding(.vertical, Look.Space.x12)
            Spacer(minLength: Look.Space.x8)
            Text(status).font(Look.body).foregroundStyle(Look.windowHint).multilineTextAlignment(.trailing)
        }
    }

    private var general: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("General").font(Look.section).padding(.bottom, Look.Space.x4).accessibilityAddTraits(.isHeader)
            SettingsRow {
                navigation.push(.shortcuts)
            } label: {
                Text("Shortcuts").font(Look.rowTitle)
                Spacer()
                Text("Dictation and search").foregroundStyle(Look.windowHint)
            }
            SettingsRow {
                navigation.push(.position)
            } label: {
                Text("Morse position").font(Look.rowTitle)
                Spacer()
                Text(position.title).foregroundStyle(Look.windowHint)
            }
            SettingsRow {
                navigation.presentSetup()
                model.beginSetup()
            } label: {
                Text("Set up Morse").font(Look.rowTitle)
                Spacer()
                Text("Guided setup and practice").foregroundStyle(Look.windowHint)
            }
            .focused($setupFocused)
            .onAppear {
                if navigation.restoreSetupFocus {
                    setupFocused = true
                    navigation.restoreSetupFocus = false
                }
            }
            SettingsRow {
                navigation.push(.updates)
            } label: {
                Text("Updates").font(Look.rowTitle)
                Spacer()
                Text(updates.status.summary).font(Look.body, tabular: true).foregroundStyle(Look.windowHint)
            }
        }
    }

    private var connections: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Models and connections").font(Look.section).accessibilityAddTraits(.isHeader)
            SettingsRow {
                navigation.push(.accounts)
            } label: {
                Text("Accounts & API keys").font(Look.rowTitle)
                Spacer()
                let count = settings.configured.count
                Text(count == 0 ? "Add account" : "\(count) saved").foregroundStyle(Look.windowHint)
            }
            SettingsRow {
                navigation.push(.local)
            } label: {
                Text("Local models").font(Look.rowTitle)
                Spacer()
                Text(model.localDownloadSummary).foregroundStyle(Look.windowHint)
            }
            SettingsRow {
                navigation.push(.agents)
            } label: {
                Text("Coding agents").font(Look.rowTitle)
                Spacer()
                Text(model.agentHooks.summary).foregroundStyle(Look.windowHint)
            }
        }
        .onAppear { model.agentHooks.refresh() }
    }
}

struct DictationSettings: View {
    let model: AppModel
    private var settings: ProviderSettings { model.providers }
    private var navigation: SettingsNavigation { MainWindow.settings }
    @AppStorage(QuietSound.key, store: AppDefaults.shared) private var quiet = false

    var body: some View {
        if !model.dictationEnabled {
            Button("Turn on Dictation") { model.dictationEnabled = true }.morseButton()
        }
        Text("Speech recognition runs on this Mac. Online polishing sends text to the service you choose.")
            .settingsNote()
        VStack(spacing: 0) {
            SettingsRow {
                navigation.push(.shortcuts)
            } label: {
                Text("Shortcuts").font(Look.rowTitle)
                Spacer()
                if let key = model.activeKeys.holdKey ?? model.activeKeys.tapKey {
                    KeyCap(label: key.label).font(Look.label)
                }
            }
            taskRow(.cleanup)
            taskRow(.speech)
            if settings.offersClaudeSetup { taskRow(.polish) }
            SettingsRow {
                navigation.push(.local)
            } label: {
                Text("Local models").font(Look.rowTitle)
                Spacer()
                Text("Manage downloads").foregroundStyle(Look.windowHint)
            }
            SwitchRow("Turn other sound down while I dictate", isOn: $quiet)
                .labeledContentStyle(RowLabeledContentStyle())
                .font(Look.rowTitle)
                .frame(minHeight: Look.Row.regular)
        }
        if let failure = model.speechModels.failure { Text(failure).settingsNote() }
    }

    private func taskRow(_ task: ProviderTask) -> some View {
        let choice = model.current(task)
        let name = settings.problem(for: task) ?? (choice.item == nil ? "Off" : settings.label(choice))
        return SettingsRow {
            navigation.push(.task(task))
        } label: {
            Text(SettingsNavigation.Screen.task(task).title).font(Look.rowTitle)
            Spacer(minLength: Look.Space.x8)
            Text(name).foregroundStyle(Look.windowHint).multilineTextAlignment(.trailing)
        }
    }
}

struct ProvidersSettingsView: View {
    let model: AppModel
    private var settings: ProviderSettings { model.providers }
    private var navigation: SettingsNavigation { MainWindow.settings }

    var body: some View {
        Text("Manage connections here. Choose how to use them in Dictation and Meetings.").settingsNote()
        VStack(alignment: .leading, spacing: 0) {
            ForEach(settings.visibleProviders.filter { $0 != .onDevice }, id: \.self) { item in
                ProviderRow(settings: settings, item: item, detail: status(item)) {
                    navigation.push(.connection(item))
                }
            }
            if settings.offersClaudeSetup, !settings.visibleProviders.contains(.claudeCLI) {
                ProviderRow(settings: settings, item: .claudeCLI, detail: "Set up…") {
                    navigation.push(.editor(.polish, .claudeCLI))
                }
            }
            Button {
                navigation.push(.add(nil))
            } label: {
                Label("Add provider…", systemImage: "plus")
            }.settingsLink()
        }
        HStack {
            let providers = defaults
            PaperPicker(
                title: "Use defaults from a provider",
                rows: providers.indices.map { .action(id: String($0), name: settings.title(providers[$0])) },
                current: nil, edge: .trailing
            ) { pick in
                if case .action(let id) = pick, let index = Int(id), providers.indices.contains(index) {
                    navigation.push(.defaults(providers[index]))
                }
            } label: { open in
                PaperTrigger(open: open) {
                    HStack(spacing: Look.Space.x8) {
                        Text("Use defaults").underline()
                        Image(systemName: "chevron.down").font(Look.caption)
                    }.font(Look.bodyMedium).foregroundStyle(Look.windowLink)
                }
            }
            .accessibilityLabel("Use defaults from a provider")
        }
    }

    private var defaults: [ProviderItem] {
        let featured = settings.visibleProviders.filter { $0.isChatGPT }
        let others = settings.visibleProviders.filter {
            $0 != .onDevice && !$0.isChatGPT && !settings.recommended(from: $0).isEmpty
        }
        return featured + [.onDevice] + others
    }

    private func status(_ item: ProviderItem) -> String {
        if item == .chatGPT(nil) { return "Connect…" }
        if let profile = settings.profile(item) {
            return settings.accountLabel(profile) + " · " + settings.status(item)
        }
        return settings.status(item)
    }
}

/// Where Morse shows, saved as it's picked.
struct SettingsRow<Label: View>: View {
    let action: () -> Void
    @ViewBuilder let label: Label
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: Look.Space.x8) {
                label
                Image(systemName: "chevron.right").font(Look.caption).foregroundStyle(Look.windowHint)
                    .accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity, minHeight: Look.Row.regular, alignment: .leading)
            .contentShape(.rect)
            .background(hovered ? Look.hover : .clear, in: .rect(cornerRadius: Look.Radius.sm))
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        Hairline()
    }
}

struct ProviderRow: View {
    let settings: ProviderSettings
    let item: ProviderItem
    let detail: String
    let action: () -> Void

    var body: some View {
        SettingsRow(action: action) {
            ProviderMark(item: item)
            Text(item.isServer ? settings.title(item) : item.name).font(Look.rowTitle).lineLimit(2).truncationMode(
                .middle)
            Spacer(minLength: Look.Space.x4)
            Text(detail).font(Look.callout).foregroundStyle(Look.windowHint)
                .lineLimit(2).truncationMode(.middle).multilineTextAlignment(.trailing)
        }
    }
}

struct AddProvider: View {
    let model: AppModel
    let task: ProviderTask?
    private var navigation: SettingsNavigation { MainWindow.settings }

    var body: some View {
        let items = model.providers.addable(for: task)
        let accounts = items.filter { !$0.isServer }
        let servers = items.filter(\.isServer)
        if !accounts.isEmpty { section("Accounts", accounts) }
        if !servers.isEmpty {
            section("Optional servers", servers)
            Text("Local models work without a separate server.").settingsNote()
        }
    }

    private func section(_ title: String, _ items: [ProviderItem]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(Look.section).accessibilityAddTraits(.isHeader)
            ForEach(items, id: \.self) { item in
                ProviderRow(settings: model.providers, item: item, detail: detail(item)) {
                    navigation.push(.connection(item))
                }
            }
        }
    }

    private func detail(_ item: ProviderItem) -> String {
        if item == .chatGPT(nil) {
            return model.accounts.chatGPTIDs.isEmpty ? "Use your plan" : "Add another account"
        }
        if model.providers.configured.contains(item) { return model.providers.status(item) }
        return item.purpose
    }
}

extension View {
    func settingsLink() -> some View {
        buttonStyle(.plain).foregroundStyle(Look.windowLink).underline().frame(minHeight: Look.hitTarget)
    }
}

extension ProviderItem {
    var isServer: Bool {
        if case .api(let provider) = self { return provider.editableAddress }
        return false
    }

    var purpose: String {
        ProviderTask.allCases.filter(supports).map(\.rawValue).joined(separator: ", ")
    }
}

struct ConnectionStatus: View {
    let settings: ProviderSettings
    let item: ProviderItem

    var body: some View {
        HStack(spacing: Look.Space.x6) {
            if settings.problem(item) != nil {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Look.warning).accessibilityHidden(
                    true)
            }
            Text(settings.status(item)).foregroundStyle(Look.windowHint)
        }
        .font(Look.callout).fixedSize(horizontal: false, vertical: true).multilineTextAlignment(.trailing)
    }
}
