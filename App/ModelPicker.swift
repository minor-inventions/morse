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
        PageTitle(title: task.rawValue)
        if let failure { Text(failure).settingsNote() }
        if task == .speech, let issue = model.speechModels.failure { Text(issue).settingsNote() }
        ForEach(settings.items(for: task, localReady: localReady), id: \.self) { item in
            VStack(alignment: .leading, spacing: 0) {
                groupTitle(item)
                if case .chatGPT = item, settings.profile(item)?.status != .ready {
                    ChatGPTAccountField(model: model, item: item, show: connected, compact: true)
                } else {
                    let choices = settings.options(item, for: task)
                    ForEach(choices, id: \.id) { choice in row(choice) }
                    extraOptions(item, choices: choices)
                }
            }
        }
        HStack {
            if task != .speech {
                Button("Other providers…") { navigation.push(.add(task)) }.settingsLink()
            }
            Spacer()
            if (task == .cleanup && model.cleanup.enabled) || (task == .assistant && model.assistant.brain != .off) {
                Button("Turn off " + task.rawValue) { choose(.off(task)) }.settingsLink()
            }
        }
        if task == .assistant {
            AssistantSettingsView(model: model, settings: model.assistant) { navigation.push(.connection(.exa)) }
        }
        if task == .cleanup {
            Text("Morse skips cleanup for simple dictations and private fields. Audio stays on this Mac.")
                .settingsNote()
        }
    }

    private func groupTitle(_ item: ProviderItem) -> some View {
        HStack(spacing: Look.Space.x8) {
            ProviderMark(item: item)
            Text(item.name).font(Look.section).accessibilityAddTraits(.isHeader)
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

    @ViewBuilder private func row(_ choice: ProviderChoice) -> some View {
        let title = settings.label(choice)
        ModelLine(title: title, detail: detail(choice)) {
            if case .speech(let speech) = choice, model.speechModels.loading?.model == speech {
                ProgressView().controlSize(.small).accessibilityLabel("Preparing " + title)
            } else if let asset = choice.asset, !model.ready(asset) {
                DownloadControl(model: model, asset: asset)
            } else if case .speech(let speech) = choice, choice == model.current(.speech),
                model.speechModels.active != speech
            {
                Button("Retry") { Task { await model.speechModels.choose(speech) } }.reviewButton()
                    .accessibilityLabel("Retry loading " + title)
            } else if choice == model.current(task) {
                Label("Selected", systemImage: "checkmark")
                    .font(Look.callout).foregroundStyle(Look.windowHint)
            } else {
                Button("Use") { choose(choice) }.reviewButton()
                    .accessibilityLabel("Use \(title) for \(task.rawValue)")
            }
        }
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

    private func connected(_ item: ProviderItem?) {
        if let item { navigation.connected(item) }
    }

    private func choose(_ choice: ProviderChoice) {
        let review = SelectionReview(choice, model: model)
        if choice.item != nil && (choice.item != .onDevice || !review.message.isEmpty) {
            navigation.push(.review(choice))
        } else if model.apply(choice) {
            navigation.show()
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
