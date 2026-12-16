import MorseModels
import MorseSpeech
import SwiftUI

struct ModelPicker: View {
    let model: AppModel
    let task: ProviderTask
    private var settings: ProviderSettings { model.providers }
    private var navigation: SettingsNavigation { MainWindow.settings }
    @State private var failure: String?

    private var localReady: Bool {
        settings.options(.onDevice, for: task).contains { choice in
            choice.asset.map(model.ready) ?? false
        }
    }

    var body: some View {
        if task == .cleanup {
            Text("Morse skips simple dictations and private fields. Audio stays on this Mac.")
                .font(Look.body).foregroundStyle(Look.windowHint).fixedSize(horizontal: false, vertical: true)
        }
        if task == .cleanup || task == .assistant { row(.off(task)) }
        if let failure { Text(failure).settingsNote() }
        if task == .speech, let issue = model.speechModels.failure { Text(issue).settingsNote() }
        ForEach(settings.items(for: task, localReady: localReady), id: \.self) { item in
            VStack(alignment: .leading, spacing: 0) {
                groupTitle(item)
                if case .chatGPT = item, settings.profile(item)?.status != .ready {
                    ChatGPTAccountField(model: model, item: item, show: navigation.connected, compact: true)
                } else {
                    let choices = settings.options(item, for: task)
                    ForEach(choices, id: \.id) { choice in row(choice) }
                    extraOptions(item, choices: choices)
                }
            }
        }
        if task != .speech {
            Button("Other providers…") { navigation.push(.add(task)) }.settingsLink()
        }
        if task == .assistant {
            AssistantSettingsView(model: model, settings: model.assistant) { navigation.push(.connection(.exa)) }
        }
    }

    private func groupTitle(_ item: ProviderItem) -> some View {
        HStack(spacing: Look.Space.x8) {
            ProviderMark(item: item, size: Look.Space.x16 + Look.Space.x2)
            Text(item.isServer ? settings.title(item) : item.name)
                .font(Look.groupLabel).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            if let profile = settings.profile(item) {
                Button(settings.accountLabel(profile)) { navigation.push(.connection(item)) }
                    .lineLimit(1).truncationMode(.middle).settingsLink().font(Look.callout)
            } else if item.agent {
                Button("Manage…") { navigation.push(.connection(item)) }.settingsLink().font(Look.callout)
            }
        }
        .padding(.bottom, Look.Space.x6)
    }

    private func row(_ choice: ProviderChoice) -> some View {
        let title = choice.item == nil ? "Off" : settings.label(choice)
        let description = detail(choice)
        let selected = choice == model.current(task)
        let missing = choice.asset.flatMap { model.ready($0) ? nil : $0 }
        let label = HStack(spacing: Look.Space.x12) {
            Image(systemName: selected ? "circle.inset.filled" : "circle")
                .font(Look.reading).foregroundStyle(selected ? Look.ink : Look.windowHint)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Look.Space.x2) {
                Text(title).font(Look.rowTitle)
                if !description.isEmpty { Text(description).font(Look.callout).foregroundStyle(Look.windowHint) }
            }
            Spacer(minLength: 0)
        }
        .frame(minHeight: description.isEmpty ? Look.Row.regular : Look.titleRow)
        .contentShape(.rect)
        return VStack(spacing: 0) {
            HStack(spacing: Look.Space.x8) {
                if selected || missing != nil || isLoading(choice) {
                    label.accessibilityElement(children: .combine).accessibilityAddTraits(selected ? .isSelected : [])
                } else {
                    Button {
                        choose(choice)
                    } label: {
                        label
                    }.buttonStyle(.plain)
                }
                if isLoading(choice) {
                    ProgressView().controlSize(.small).accessibilityLabel("Preparing " + title)
                } else if let missing {
                    DownloadControl(model: model, asset: missing)
                } else if case .speech(let speech) = choice, selected, model.speechModels.active != speech {
                    Button("Retry") { Task { await model.speechModels.choose(speech) } }.reviewButton()
                        .accessibilityLabel("Retry loading " + title)
                }
            }
            Hairline()
        }
    }

    private func isLoading(_ choice: ProviderChoice) -> Bool {
        if case .speech(let speech) = choice { return model.speechModels.loading?.model == speech }
        return false
    }

    private func detail(_ choice: ProviderChoice) -> String {
        if case .speech(let speech) = choice, let asset = choice.asset {
            let description = speech == .ultra ? "English. Tuned for code words." : speech.purpose
            return model.ready(asset) ? description : description + " " + model.detail(for: asset)
        }
        if let asset = choice.asset { return model.detail(for: asset) }
        if case .api(let provider) = choice.item { return provider.model(choice.id)?.purpose ?? "" }
        return ""
    }

    @ViewBuilder private func extraOptions(_ item: ProviderItem, choices: [ProviderChoice]) -> some View {
        if case .chatGPT(let id?) = item {
            PlanCatalogControls(settings: settings, id: id, empty: choices.isEmpty)
        } else if item.agent, let source = settings.connection(item) {
            if choices.isEmpty || (settings.hasAgentLogin(item) && settings.catalogs[source] == nil) {
                AgentAccountField(settings: settings, item: item, compact: true)
                    .padding(.top, Look.Space.x8)
            }
        } else if item != .onDevice {
            HStack(spacing: Look.Space.x12) {
                if item == .fish {
                    Button("Choose voice…") { navigation.push(.editor(task, item)) }.settingsLink()
                } else if item == .local {
                    Button("Server and model…") { navigation.push(.editor(task, item)) }.settingsLink()
                } else if case .api(let provider) = item, settings.canUse(provider),
                    task == .assistant || provider.api == .openAIChat
                {
                    Button("Enter model ID…") { navigation.push(.editor(task, item)) }.settingsLink()
                }
                if item != .local {
                    Button(choices.isEmpty ? "Connect…" : "Manage…") { navigation.push(.connection(item)) }
                        .settingsLink()
                }
            }.padding(.top, Look.Space.x8)
        }
    }

    private func choose(_ choice: ProviderChoice) {
        let review = SelectionReview(choice, model: model)
        if choice.item != nil && (choice.item != .onDevice || !review.message.isEmpty) {
            navigation.push(.review(choice))
        } else if model.apply(choice) {
            navigation.finish()
        } else {
            failure = "The model or account changed. Choose again."
        }
    }
}

private struct PlanCatalogControls: View {
    let settings: ProviderSettings
    let id: UUID
    let empty: Bool
    @State private var loading = false
    @State private var retry = 0

    var body: some View {
        HStack {
            if loading {
                ProgressView().controlSize(.small)
                Text("Loading models…").settingsNote()
            } else if empty {
                Text(settings.problem(.chatGPT(id)) ?? "No models available.").settingsNote()
                Button("Retry") { retry += 1 }.settingsLink()
            } else {
                Text("Using your ChatGPT plan or credits").font(Look.callout).foregroundStyle(Look.windowHint)
                Spacer()
                Link("Manage usage", destination: planUsage).font(Look.callout).settingsLink()
            }
        }
        .padding(.top, Look.Space.x8)
        .task(id: retry) {
            guard !AppDefaults.snapshotting, retry > 0 || settings.catalogs[.chatGPT(id)] == nil else { return }
            loading = true
            defer { loading = false }
            try? await settings.load(.chatGPT(id))
        }
    }
}
