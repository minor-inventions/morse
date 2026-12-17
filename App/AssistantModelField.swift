import MorseModels
import MorseSpeech
import SwiftUI

/// A draft for choices that permit manual IDs. Leaving the editor never applies the draft.
struct AssistantModelField: View {
    let settings: ProviderSettings
    let task: ProviderTask
    let item: ProviderItem
    let previous: ProviderChoice?
    let submit: (ProviderChoice) -> Void
    @State private var address = ""
    @State private var model = ""
    @State private var loading = false
    @State private var message: String?

    private var source: ProviderConnection? { settings.connection(item) }

    private var draft: ProviderChoice? {
        let id = model.trimmingCharacters(in: .whitespacesAndNewlines)
        if id.isEmpty { return nil }
        if case .api(let provider) = item, !settings.canUse(provider) { return nil }
        if task == .cleanup, case .api(let provider) = item { return .cleanup(provider, id, address) }
        return source.map { .assistant(ModelSelection(connection: $0, modelID: id)) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Look.Space.x16) {
            Label {
                Text(task.rawValue + " model").font(Look.groupLabel)
            } icon: {
                ProviderMark(item: item)
            }
            TextField("Model ID", text: $model)
            if let source, task == .assistant {
                HStack {
                    Button("Load models") { loading = true }.reviewButton().disabled(loading)
                    if loading { ProgressView().controlSize(.small) }
                    if let models = settings.catalogs[source], !models.isEmpty {
                        PaperPicker(
                            title: "Choose a model", rows: models.map { .choice(id: $0.id, name: $0.name) },
                            current: model, search: PaperSearch(prompt: "Search models", noun: "models")
                        ) { pick in
                            if case .choice(let id) = pick { model = id }
                        } label: { open in
                            PaperTrigger(open: open) {
                                HStack(spacing: Look.Space.x6) {
                                    Text("Choose…").font(Look.bodyMedium)
                                    Image(systemName: "chevron.down").font(Look.caption).foregroundStyle(Look.quiet)
                                }
                                .foregroundStyle(Look.ink)
                            }
                        }
                        .accessibilityLabel("Choose a model")
                    }
                }
                .task(id: loading) {
                    guard loading, !AppDefaults.snapshotting else { return }
                    defer { if !Task.isCancelled { loading = false } }
                    do {
                        try await settings.load(source)
                        message =
                            settings.catalogs[source]?.isEmpty == true ? "No models listed. Enter a model ID." : nil
                    } catch {
                        if !Task.isCancelled { message = modelLoadFailure(error) }
                    }
                }.id(source)
            }
            if let message { Text(message).settingsNote() }
            HStack {
                Spacer()
                Button("Cancel") { MainWindow.settings.back() }.reviewButton().keyboardShortcut(.cancelAction)
                Button("Continue") { if let draft { submit(draft) } }
                    .reviewButton(prominent: true).keyboardShortcut(.defaultAction).disabled(draft == nil)
            }
        }
        .onAppear {
            if task == .cleanup, case .api(let provider) = item {
                model = settings.cleanup.model(for: provider)
                address = settings.cleanup.address(for: provider)
            } else if let source {
                model = settings.assistant.model(for: source)
            }
            if let previous { model = previous.id }
        }
        .onChange(of: message) { _, value in
            if let value { AccessibilityNotification.Announcement(value).post() }
        }
    }
}

func modelLoadFailure(_ error: any Error) -> String {
    if case AssistantError.badKey = error { return "Key rejected. Replace the key in Settings." }
    return "Couldn’t load models. Try again or enter a model ID."
}
