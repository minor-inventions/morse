import MorseModels
import MorseSpeech
import SwiftUI

struct ModelPicker: View {
    let model: AppModel
    let task: ProviderTask
    private var settings: ProviderSettings { model.providers }
    private var navigation: SettingsNavigation { MainWindow.settings }
    var changingAssistant = false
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
        if task == .assistant {
            if let selection = model.assistant.selection, !changingAssistant, settings.problem(for: .assistant) == nil {
                groupTitle(selection.connection.item)
                row(.assistant(selection))
                HStack(spacing: Look.Space.x16) {
                    Button("Change model or account…") { navigation.push(.assistantModels) }.settingsLink()
                    Button("Turn off Assistant") { choose(.off(.assistant)) }.settingsLink()
                }
            } else {
                if model.assistant.brain == .macCommands {
                    Text("Mac commands").font(Look.rowTitle)
                    Button("Turn off Assistant") { choose(.off(.assistant)) }.settingsLink()
                } else {
                    Button("Use Mac commands") {
                        model.assistant.brain = .macCommands
                        navigation.finish()
                    }.morseButton()
                    if model.assistant.isOn { row(.off(.assistant)) }
                }
                Text("Open apps, search chosen folders and press named controls without an assistant model.")
                    .settingsNote()
                Hairline()
                Text("For other tasks, choose an account. Requests and available screen context go to that service.")
                    .settingsNote()
                choices
            }
            if !changingAssistant { AssistantSettingsView(model: model, settings: model.assistant) }
        } else {
            if task == .cleanup { row(.off(.cleanup)) }
            choices
        }
    }

    @ViewBuilder private var choices: some View {
        if let failure { Text(failure).settingsNote() }
        if task == .speech, let issue = model.speechModels.failure { Text(issue).settingsNote() }
        ForEach(settings.items(for: task, localReady: localReady), id: \.self) { item in
            VStack(alignment: .leading, spacing: 0) {
                groupTitle(item)
                if case .chatGPT = item, settings.profile(item)?.status != .ready {
                    ChatGPTAccountField(model: model, item: item, show: navigation.connected, compact: true)
                } else {
                    let choices = settings.options(item, for: task, ultraMode: model.speechModels.ultraMode)
                    if settings.connection(item)?.usesPublicCatalog == true {
                        if let active = choices.first(where: { $0 == model.current(task) }) { row(active) }
                    } else {
                        ForEach(choices, id: \.rowID) { choice in row(choice) }
                    }
                    extraOptions(item, choices: choices)
                }
            }
        }
        if task == .assistant, settings.offersClaudeSetup, !settings.visibleProviders.contains(.claudeCLI) {
            VStack(alignment: .leading, spacing: Look.Space.x6) {
                groupTitle(.claudeCLI)
                Button("Use Claude…") { navigation.push(.editor(.assistant, .claudeCLI)) }.morseButton()
                Text(
                    "Use Claude Code for Assistant. With a Claude.ai sign-in you can also polish individual dictations in history."
                ).settingsNote()
            }
        }
        // Only where something can be added: today, cleanup and the assistant.
        if !settings.addable(for: task).isEmpty {
            Button("Other providers…") { navigation.push(.add(task)) }.settingsLink()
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
            }
        }
        .padding(.bottom, Look.Space.x6)
    }

    private func row(_ choice: ProviderChoice) -> some View {
        let title = choice.item == nil ? "Off" : settings.label(choice)
        let description = detail(choice)
        let selected = choice == model.current(task)
        let missing = choice.asset.flatMap { model.ready($0) ? nil : $0 }
        let label = RadioLabel(title: title, detail: description, selected: selected)
        let modes = choice.asset == .speech(.ultra) && missing == nil ? model.speechModels : nil
        return VStack(spacing: 0) {
            UltraModeRow(models: modes) { picker in
                HStack(spacing: Look.Space.x8) {
                    if selected || missing != nil || isLoading(choice) {
                        label.accessibilityElement(children: .combine).accessibilityAddTraits(
                            selected ? .isSelected : [])
                    } else {
                        Button {
                            choose(choice)
                        } label: {
                            label
                        }.buttonStyle(.plain)
                    }
                    picker
                    if choice.asset == .speech(.cohereNano), missing == nil {
                        SpokenLanguagePicker(models: model.speechModels)
                    }
                    if isLoading(choice) {
                        ProgressView().controlSize(.small).accessibilityLabel("Preparing " + title)
                    } else if let missing {
                        DownloadControl(model: model, asset: missing)
                    } else if case .speech(let speech) = choice, selected, model.speechModels.active != speech {
                        Button("Retry") { Task { await model.speechModels.choose(speech) } }.morseButton()
                            .accessibilityLabel("Retry loading " + title)
                    }
                }
            }
            if selected, case .assistant(let selection) = choice {
                EffortPicker(
                    choice: selection,
                    effort: Binding(
                        get: { model.assistant.effort(for: selection) },
                        set: { model.assistant.setEffort($0, for: selection) })
                )
                .padding(.bottom, Look.Space.x8)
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
            if speech.ultraMode != nil && model.ready(asset) { return model.speechModels.modeDetail }
            let description = speech.downloadModel.purpose
            return model.ready(asset) ? description : description + " " + model.detail(for: asset)
        }
        if let asset = choice.asset { return model.detail(for: asset) }
        if case .api(let provider) = choice.item { return provider.model(choice.id)?.purpose ?? "" }
        return ""
    }

    @ViewBuilder private func extraOptions(_ item: ProviderItem, choices: [ProviderChoice]) -> some View {
        if case .chatGPT(let id?) = item {
            PlanCatalogControls(settings: settings, id: id, empty: choices.isEmpty)
        } else if item == .claudeCLI {
            Button("Check Claude Code…") { navigation.push(.editor(.assistant, item)) }.settingsLink()
        } else if item != .onDevice {
            HStack(spacing: Look.Space.x12) {
                if case .api(let provider) = item, settings.canUse(provider),
                    task == .assistant || provider.api == .openAIChat
                {
                    Button(provider.catalog == .openRouter ? "Search models…" : "Enter model ID…") {
                        navigation.push(.editor(task, item))
                    }.settingsLink()
                }
                Button(choices.isEmpty ? "Connect…" : "Manage…") { navigation.push(.connection(item)) }
                    .settingsLink()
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
                Text("Using ChatGPT plan").font(Look.callout).foregroundStyle(Look.windowHint)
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

private extension ProviderChoice {
    // Changing Ultra's mode changes the saved choice ID. Keep the picker and keyboard focus in place.
    var rowID: String {
        if case .speech(let model) = self { return model.downloadModel.id }
        return id
    }
}
