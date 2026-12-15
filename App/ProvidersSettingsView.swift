import MorseModels
import MorseSpeech
import SwiftUI

struct ProvidersSettingsView: View {
    let model: AppModel
    private var settings: ProviderSettings { model.providers }
    private var navigation: SettingsNavigation { MainWindow.settings }

    var body: some View {
        VStack(alignment: .leading, spacing: Look.Space.x4) {
            HStack {
                PageTitle(title: "Models")
                Spacer()
                Menu {
                    ForEach(defaults, id: \.self) { provider in
                        Button(settings.title(provider)) { navigation.push(.defaults(provider)) }
                    }
                } label: {
                    HStack(spacing: Look.Space.x8) {
                        Text("Use defaults from…")
                        Image(systemName: "chevron.down").font(Look.caption)
                    }.glassControl()
                }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
                .accessibilityLabel("Use defaults from a provider")
            }
            VStack(spacing: 0) {
                ForEach(ProviderTask.allCases, id: \.self) { task in
                    taskRow(task)
                }
            }
        }
        VStack(alignment: .leading, spacing: Look.Space.x4) {
            HStack {
                Text("Providers").font(Look.sectionLabel).foregroundStyle(Look.windowHint).accessibilityAddTraits(
                    .isHeader)
                Spacer()
                Button("Add provider…") { navigation.push(.add(nil)) }.settingsLink()
            }
            VStack(spacing: 0) {
                ForEach(settings.visibleProviders, id: \.self) { item in
                    ProviderRow(item: item, detail: status(item)) {
                        navigation.push(item == .onDevice ? .local : .connection(item))
                    }
                }
            }
        }
        HStack(spacing: Look.Space.x8) {
            Button("Shortcuts") { navigation.push(.shortcuts) }.settingsLink()
            Text("·").foregroundStyle(Look.windowHint).accessibilityHidden(true)
            Button("Updates") { navigation.push(.updates) }.settingsLink()
        }
        if let active = model.library.active {
            Button {
                navigation.push(.local)
            } label: {
                Label("Downloading " + active.name, systemImage: "arrow.down.circle")
            }.settingsLink()
        }
        if let failure = model.speechModels.failure { Text(failure).settingsNote() }
    }

    private var defaults: [ProviderItem] {
        let featured = settings.visibleProviders.filter { $0.cloud == .chatGPT }
        let others = settings.visibleProviders.filter {
            $0 != .onDevice && $0.cloud != .chatGPT && !settings.recommended(from: $0).isEmpty
        }
        return featured + [.onDevice] + others
    }

    private func status(_ item: ProviderItem) -> String {
        if item == .onDevice { return "On this Mac" }
        if item == .chatGPT(nil) { return "Connect…" }
        if let profile = settings.profile(item) {
            return settings.accountLabel(profile) + " · " + settings.status(item)
        }
        return settings.status(item)
    }

    private func taskRow(_ task: ProviderTask) -> some View {
        let choice = model.current(task)
        let item = task == .assistant ? model.assistant.selectedItem : choice.item
        let title =
            item?.cloud == .chatGPT && settings.assistant.chatGPTIDs.count == 1 ? "ChatGPT" : settings.title(item)
        let problem = settings.problem(for: task)
        let name = problem ?? settings.label(choice)
        return SettingsRow {
            navigation.push(.task(task))
        } label: {
            Text(task.rawValue).font(Look.rowTitle).fixedSize()
            Spacer(minLength: Look.Space.x8)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Look.Space.x6) {
                    Text(title).foregroundStyle(Look.windowHint)
                    if !name.isEmpty {
                        Text("·").foregroundStyle(Look.windowHint)
                        Text(name)
                    }
                }.fixedSize()
                VStack(alignment: .trailing, spacing: Look.Space.x2) {
                    Text(title).foregroundStyle(Look.windowHint).font(Look.callout)
                    if !name.isEmpty { Text(name) }
                }.lineLimit(2).truncationMode(.middle)
            }
            Image(systemName: "chevron.up.chevron.down").font(Look.caption).foregroundStyle(Look.windowHint)
        }
    }
}

struct SettingsRow<Label: View>: View {
    let action: () -> Void
    @ViewBuilder let label: Label
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: Look.Space.x8) { label }
                .frame(maxWidth: .infinity, minHeight: Look.Row.regular + Look.Space.x8, alignment: .leading)
                .contentShape(.rect)
                .background(hovered ? Look.hover : .clear, in: .rect(cornerRadius: Look.Radius.sm))
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        Hairline()
    }
}

struct ProviderRow: View {
    let item: ProviderItem
    let detail: String
    let action: () -> Void

    var body: some View {
        SettingsRow(action: action) {
            ProviderMark(item: item)
            Text(item.name).font(Look.rowTitle)
            Spacer(minLength: Look.Space.x4)
            Text(detail).font(Look.callout).foregroundStyle(Look.windowHint)
                .lineLimit(2).truncationMode(.middle).multilineTextAlignment(.trailing)
            Image(systemName: "chevron.right").font(Look.caption).foregroundStyle(Look.windowHint)
        }
    }
}

struct AddProvider: View {
    let model: AppModel
    let task: ProviderTask?
    private var navigation: SettingsNavigation { MainWindow.settings }

    var body: some View {
        PageTitle(title: "Other providers")
        let items = model.providers.all.filter(eligible)
        let accounts = items.filter { !$0.isServer }
        let servers = items.filter(\.isServer)
        if !accounts.isEmpty { section("Accounts", accounts) }
        if !AssistantSettings.Cloud.available.contains(.chatGPT), task == nil || task == .assistant || task == .cleanup
        {
            Text("ChatGPT plan sign-in is unavailable in this build. OpenAI API uses a separate key.").settingsNote()
        }
        if !servers.isEmpty {
            section("Optional servers", servers)
            Text("Local models work without a separate server.").settingsNote()
        }
    }

    private func eligible(_ item: ProviderItem) -> Bool {
        if case .chatGPT(.some) = item { return false }
        if item == .exa { return task == nil && (model.assistantMayAct || model.providers.hasKey(.exa)) }
        if let task, !item.supports(task) { return false }
        return item != .onDevice
    }

    private func section(_ title: String, _ items: [ProviderItem]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(Look.sectionLabel).foregroundStyle(Look.windowHint)
            ForEach(items, id: \.self) { item in
                ProviderRow(item: item, detail: detail(item)) {
                    if item == .local {
                        navigation.push(.editor(.assistant, .local))
                    } else {
                        navigation.push(.connection(item))
                    }
                }
            }
        }
    }

    private func detail(_ item: ProviderItem) -> String {
        if item == .chatGPT(nil) {
            return model.assistant.chatGPTIDs.isEmpty ? "Use your plan" : "Add another account"
        }
        if model.providers.configured.contains(item) || item.agent { return model.providers.status(item) }
        return item.purpose
    }
}

extension View {
    func settingsLink() -> some View {
        buttonStyle(.plain).foregroundStyle(Look.windowLink).frame(minHeight: Look.hitTarget)
    }
}

extension ProviderItem {
    var isServer: Bool {
        if case .api(let provider) = self { return provider.editableAddress }
        return self == .local
    }

    var purpose: String {
        if self == .exa { return "Web search" }
        return ProviderTask.allCases.filter(supports).map(\.rawValue).joined(separator: ", ")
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
