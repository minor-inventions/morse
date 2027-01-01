import MorseModels
import MorseShell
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
        if task == .summaries {
            Text(
                "Choose an online model and Morse sends it the text of future meetings, including people’s words, names and which lines you emphasized. Audio and private notes stay on this Mac. If that model can’t write a summary, this Mac does."
            )
            .font(Look.body).fixedSize(horizontal: false, vertical: true)
        }
        if task == .polish {
            Text("Polish one past dictation from its menu in Dictation. Only that dictation is sent, when you ask.")
                .settingsNote()
        }
        if task != .speech && task != .summaries { row(.off(task)) }
        choices
    }

    @ViewBuilder private var choices: some View {
        if let failure { Text(failure).settingsNote() }
        if task == .speech, let issue = model.speechModels.failure { Text(issue).settingsNote() }
        ForEach(settings.items(for: task, localReady: localReady), id: \.self) { item in
            VStack(alignment: .leading, spacing: 0) {
                groupTitle(item)
                if case .chatGPT = item, settings.profile(item)?.status != .ready {
                    ChatGPTAccountField(
                        model: model, item: item,
                        show: { navigation.connected($0, known: $1, settings: settings) }, compact: true)
                } else {
                    let choices = settings.options(item, for: task)
                    if settings.connection(item)?.usesPublicCatalog == true {
                        if let active = choices.first(where: { $0 == model.current(task) }) { row(active) }
                    } else {
                        ForEach(choices, id: \.id) { choice in row(choice) }
                    }
                    extraOptions(item, choices: choices)
                }
            }
        }
        if task == .polish, settings.offersClaudeSetup, !settings.visibleProviders.contains(.claudeCLI) {
            VStack(alignment: .leading, spacing: Look.Space.x6) {
                groupTitle(.claudeCLI)
                Button("Use Claude…") { navigation.push(.editor(.polish, .claudeCLI)) }.morseButton()
                Text(
                    "Uses Claude Code with your Claude.ai sign-in."
                ).settingsNote()
            }
        }
        // Only where something can be added: today, cleanup.
        if task != .polish, !settings.addable(for: task).isEmpty {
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
        return VStack(spacing: 0) {
            SpeechOptionRow(picker: SpeechOptionPicker(model: model, asset: choice.asset)) { picker in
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
                    if isLoading(choice) {
                        ProgressView().controlSize(.small).accessibilityLabel("Preparing " + title)
                    } else if let asset = missing ?? unloaded(choice) {
                        DownloadControl(model: model, asset: asset)
                    }
                }
            }
            Hairline()
        }
    }

    private func isLoading(_ choice: ProviderChoice) -> Bool {
        if case .speech(let speech) = choice { return model.speechModels.loading?.model == speech }
        return false
    }

    /// The picked speech model, downloaded, when its load failed.
    private func unloaded(_ choice: ProviderChoice) -> LocalAsset? {
        guard case .speech(let speech) = choice, model.speechModels.needsLoad(speech) else { return nil }
        return choice.asset
    }

    private func detail(_ choice: ProviderChoice) -> String {
        if case .speech(let speech) = choice, let asset = choice.asset {
            if speech.option == .mode, model.ready(asset) { return model.speechModels.summary(of: speech, ready: true) }
            let description = speech.purpose
            return model.ready(asset) ? description : description + " " + model.detail(for: asset)
        }
        if let asset = choice.asset { return model.detail(for: asset) }
        if case .summary(let summary) = choice {
            if summary == .onThisMac {
                return settings.localWriters.isEmpty
                    ? "Needs Gemma 4 E2B from Local models, or Apple Intelligence."
                    : settings.localWriters.map(\.name).joined(separator: ", then ") + ". Nothing is sent."
            }
            return summary.purpose
        }
        if case .api(let provider) = choice.item { return provider.model(choice.id)?.purpose ?? "" }
        return ""
    }

    @ViewBuilder private func extraOptions(_ item: ProviderItem, choices: [ProviderChoice]) -> some View {
        if case .chatGPT(let id?) = item {
            PlanCatalogControls(settings: settings, id: id, empty: choices.isEmpty)
        } else if item == .claudeCLI {
            Button("Check Claude Code…") { navigation.push(.editor(.polish, item)) }.settingsLink()
        } else if item != .onDevice {
            let connected = settings.configured.contains(item)
            if connected, choices.isEmpty, let issue = settings.problem(item) ?? missing(item) {
                Text(issue).settingsNote()
            }
            HStack(spacing: Look.Space.x12) {
                if case .api(let provider) = item, settings.canUse(provider), provider.api == .openAIChat {
                    Button(provider.catalog == .openRouter ? "Search models…" : "Enter model ID…") {
                        navigation.push(.editor(task, item))
                    }.settingsLink()
                }
                Button(connected ? "Manage…" : "Connect…") { navigation.push(.connection(item)) }
                    .settingsLink()
            }.padding(.top, Look.Space.x8)
        }
    }

    private func missing(_ item: ProviderItem) -> String? {
        guard task == .summaries, settings.connection(item).map(settings.hasCatalog) == true else { return nil }
        return "None of this account’s models can write meeting summaries in Morse."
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
