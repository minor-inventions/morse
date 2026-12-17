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

    private var source: ProviderConnection? {
        item == .local ? ProviderSettings.local(address) : settings.connection(item)
    }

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
            if item == .local {
                TextField("Server", text: $address, prompt: Text(AssistantSettings.localAddress))
                Text("Use an OpenAI-compatible server on this Mac, such as Ollama or LM Studio.").settingsNote()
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
            } else {
                address = settings.assistant.localAddress
                if let source { model = settings.assistant.model(for: source) }
            }
            if let previous {
                model = previous.id
                if case .assistant(let selection) = previous, case .local(let url) = selection.connection {
                    address = url.absoluteString
                }
            }
        }
        .onChange(of: message) { _, value in
            if let value { AccessibilityNotification.Announcement(value).post() }
        }
        .onChange(of: address) {
            loading = false; message = nil
        }
    }
}

func modelLoadFailure(_ error: any Error) -> String {
    if case AssistantError.badKey = error { return "Key rejected. Replace the key in Settings." }
    return "Couldn’t load models. Try again or enter a model ID."
}

struct AssistantModelButton: View {
    let model: AppModel
    let compact: Bool
    let open: () -> Void

    var body: some View {
        let choice = model.assistant.selection ?? model.assistant.pausedSelection
        let name = choice.map { model.providers.label(.assistant($0)) } ?? "Choose model"
        Button(action: open) {
            HStack(spacing: Look.Space.x6) {
                if compact {
                    Image(systemName: "gearshape")
                } else {
                    if let item = choice?.connection.item { ProviderMark(item: item, size: Look.Space.x16) }
                    Text(name).lineLimit(1).truncationMode(.middle)
                    Image(systemName: "chevron.right").font(Look.caption)
                }
            }
            .font(Look.bodyMedium)
            .padding(.horizontal, compact ? 0 : Look.Space.x12)
            .frame(minWidth: Look.Row.compact, minHeight: Look.Row.compact)
            .contentShape(.capsule)
            .assistantGlass(in: Capsule(), interactive: true)
        }
        .buttonStyle(.plain)
        .help("Assistant settings")
        .accessibilityLabel("Assistant model")
        .accessibilityValue(name)
    }
}
