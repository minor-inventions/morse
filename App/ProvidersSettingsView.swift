import MorseModels
import SwiftUI

struct ProvidersSettingsView: View {
    let model: AppModel
    @State private var adding = false
    @State private var detail: ProviderItem?
    private enum Control: Hashable { case add, task(ProviderTask), connection(ProviderItem) }
    @AccessibilityFocusState private var focused: Control?
    @FocusState private var keyboardFocus: Control?
    @State private var returnTo: Control?
    private var settings: ProviderSettings { model.providers }

    var body: some View {
        GeometryReader { space in
            let inset = Look.inset(for: space.size.width)
            ScrollView {
                VStack(alignment: .leading, spacing: Look.Space.x24) {
                    if detail != nil || adding {
                        Button {
                            back()
                        } label: {
                            Label("Providers", systemImage: "chevron.left")
                        }
                        .buttonStyle(.plain).keyboardShortcut(.cancelAction)
                    }
                    if let detail {
                        ConnectionDetail(model: model, item: detail) {
                            if let item = $0 { self.detail = item } else { back() }
                        }
                        .id(detail)
                    } else if adding {
                        PageTitle(title: "Add connection")
                        connections(
                            settings.all.filter { item in
                                if case .chatGPT(.some) = item { return false }
                                return item != .local && (item != .exa || model.assistantMayAct)
                            }, catalog: true)
                    } else {
                        defaults
                        VStack(alignment: .leading, spacing: Look.Space.x8) {
                            SectionTitle("Connections")
                            connections(settings.configured, catalog: false)
                        }
                    }
                }
                .frame(maxWidth: Look.pageWidth, alignment: .leading)
                .padding(.horizontal, inset).padding(.top, Look.titleRow + Look.Space.x8).padding(
                    .bottom, Look.Space.x24
                )
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .id(detail?.name ?? (adding ? "add" : "providers"))
            .onAppear {
                guard detail == nil, !adding, let returnTo else { return }
                let target: Control
                if case .connection(let item) = returnTo, !settings.configured.contains(item) {
                    target = .add
                } else {
                    target = returnTo
                }
                focused = target
                keyboardFocus = target
                self.returnTo = nil
            }
        }
        .background(Look.surface)
        .toolbar { ToolbarSteady() }
    }

    private func back() {
        detail = nil
        adding = false
    }

    private var defaults: some View {
        VStack(alignment: .leading, spacing: Look.Space.x8) {
            SectionTitle("Defaults")
            ProviderCard {
                ForEach(ProviderTask.allCases, id: \.self) { task in
                    if task != .assistant { Hairline() }
                    ProviderModelMenu(
                        model: model, task: task, items: choices(task),
                        open: { item in
                            returnTo = .task(task)
                            if let item { detail = item } else { adding = true }
                        }
                    ) {
                        DefaultLabel(model: model, task: task)
                    }
                    .focused($keyboardFocus, equals: .task(task))
                    .accessibilityFocused($focused, equals: .task(task))
                    .accessibilityLabel(task.rawValue)
                    .accessibilityValue(summary(model, task))
                    .help(summary(model, task))
                }
            }
            Label("Speech recognition runs on this Mac.", systemImage: "mic")
                .font(Look.callout).foregroundStyle(Look.quiet)
                .padding(.leading, Look.Row.inset)
        }
    }

    private func choices(_ task: ProviderTask) -> [ProviderItem] {
        switch task {
        case .assistant:
            return settings.configured.filter { $0.cloud != nil } + [.local]
        case .cleanup:
            return CleanupProvider.all.filter {
                settings.hasKey(.api($0)) || $0.editableAddress || $0 == model.cleanup.provider
            }
            .map(ProviderItem.api)
        case .voice: return settings.hasKey(.fish) ? [.local, .fish] : [.local]
        }
    }

    private func connections(_ items: [ProviderItem], catalog: Bool) -> some View {
        ProviderCard {
            ForEach(items, id: \.self) { item in
                if item != items.first { Hairline() }
                Button {
                    if !catalog { returnTo = .connection(item) }
                    detail = item
                } label: {
                    HStack(spacing: Look.Space.x12) {
                        ProviderMark(item: item)
                        let name = catalog ? item.name : settings.title(item)
                        Text(name).lineLimit(1).truncationMode(.middle).help(name)
                        Spacer(minLength: 0)
                        if catalog {
                            Text(item.purpose).foregroundStyle(Look.quiet).font(.callout)
                        } else {
                            ConnectionStatus(settings: settings, item: item)
                        }
                        Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(Look.quiet)
                            .accessibilityHidden(true)
                    }
                    .frame(minHeight: Look.Row.regular).contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityFocused($focused, equals: .connection(item))
                .focused($keyboardFocus, equals: .connection(item))
            }
            if !catalog {
                if !items.isEmpty { Hairline() }
                Button {
                    returnTo = .add
                    adding = true
                } label: {
                    HStack(spacing: Look.Space.x12) {
                        Image(systemName: "plus").frame(width: 24).foregroundStyle(Look.quiet).accessibilityHidden(true)
                        Text("Add connection…").foregroundStyle(Look.accentText)
                        Spacer()
                    }.frame(minHeight: Look.Row.regular).contentShape(.rect)
                }.buttonStyle(.plain)
                    .accessibilityFocused($focused, equals: .add)
                    .focused($keyboardFocus, equals: .add)
            }
        }
    }
}

extension ProviderItem {
    var purpose: String {
        switch self {
        case .api(.anthropic), .api(.openAI): "Assistant, Cleanup"
        case .api: "Cleanup"
        case .fish: "Voice"
        case .exa: "Web search"
        default: "Assistant"
        }
    }
}

struct ProviderCard<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content }
            .padding(.horizontal, Look.Row.inset)
            .background(Look.hover, in: RoundedRectangle(cornerRadius: Look.Radius.lg, style: .continuous))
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
            Text(settings.status(item)).foregroundStyle(Look.quiet)
        }
        .font(.callout).fixedSize(horizontal: false, vertical: true).layoutPriority(1)
    }
}

private extension ProviderSettings {
    func defaultIssue(_ task: ProviderTask, item: ProviderItem) -> String? {
        if task == .voice && item == .local { return nil }
        let issue = problem(item)
        if task == .cleanup && issue != "Key rejected" && issue != "Not connected" && issue != "Server unavailable" {
            return nil
        }
        return issue
    }
}

@MainActor private func summary(_ model: AppModel, _ task: ProviderTask) -> String {
    let settings = model.providers
    let selected = settings.current(task)
    let item = task == .assistant ? model.assistant.selectedItem : selected.item
    return [settings.title(item), settings.label(selected), item.flatMap { settings.defaultIssue(task, item: $0) }]
        .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
}

struct ProviderSummary: View {
    let model: AppModel
    let task: ProviderTask
    let open: () -> Void

    var body: some View {
        LabeledContent(task.rawValue) {
            Button(action: open) {
                HStack {
                    Text(summary(model, task)).lineLimit(1).truncationMode(.middle)
                    Image(systemName: "chevron.right")
                }
            }.buttonStyle(.link).help("Change in Providers")
        }
    }
}

private struct DefaultLabel: View {
    let model: AppModel
    let task: ProviderTask

    var body: some View {
        let settings = model.providers
        let selected = settings.current(task)
        let item = task == .assistant ? model.assistant.selectedItem : selected.item
        HStack(spacing: Look.Space.x12) {
            Text(task.rawValue).frame(minWidth: 76, alignment: .leading).fixedSize()
            if let item {
                ProviderMark(item: item)
                VStack(alignment: .leading, spacing: Look.Space.x2) {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: Look.Space.x8) {
                            Text(settings.title(item)).fixedSize()
                            Spacer(minLength: 0)
                            Text(settings.label(selected)).foregroundStyle(Look.quiet).fixedSize()
                        }
                        VStack(alignment: .leading, spacing: Look.Space.x2) {
                            Text(settings.title(item))
                            Text(settings.label(selected)).foregroundStyle(Look.quiet)
                        }
                        .lineLimit(nil)
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    if settings.defaultIssue(task, item: item) != nil {
                        ConnectionStatus(settings: settings, item: item)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Spacer()
                Text("Off").foregroundStyle(Look.quiet)
            }
            Image(systemName: "chevron.up.chevron.down").font(.caption2.bold())
                .frame(width: 19, height: 19).background(Look.hover, in: Circle())
        }
        .foregroundStyle(Look.ink)
        .padding(.vertical, 6)
        .frame(minHeight: Look.Row.regular)
        .contentShape(.rect)
    }
}
