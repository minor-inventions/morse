import MorseModels
import SwiftUI

/// A draft for the choices that permit manual IDs. Closing the sheet discards every edit.
struct AssistantModelField: View {
    let settings: ProviderSettings
    let task: ProviderTask
    let item: ProviderItem
    let submit: (ProviderChoice) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var address = ""
    @State private var model = ""
    @State private var loading = false
    @State private var message: String?

    private var source: ProviderConnection? {
        item == .local ? ProviderSettings.local(address) : settings.connection(item)
    }

    private var draft: ProviderChoice? {
        let id = model.trimmingCharacters(in: .whitespacesAndNewlines)
        if item == .fish { return .fish(id) }
        if id.isEmpty { return nil }
        if case .api(let provider) = item, !settings.canUse(provider) { return nil }
        if task == .cleanup, case .api(let provider) = item { return .cleanup(provider, id, address) }
        return source.map { .assistant(ModelSelection(connection: $0, modelID: id)) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label {
                Text(settings.title(item)).font(Look.section)
            } icon: {
                ProviderMark(item: item)
            }
            if item == .local {
                TextField("Server", text: $address, prompt: Text(AssistantSettings.localAddress))
                Text("Use an OpenAI-compatible server on this Mac, such as Ollama or LM Studio.").settingsNote()
            }
            if item == .fish {
                VoiceSettingsSection(settings: settings.assistant, voice: $model)
            } else {
                TextField("Model ID", text: $model)
                if let source, task == .assistant {
                    HStack {
                        Button("Load models") { loading = true }.disabled(loading)
                        if loading { ProgressView().controlSize(.small) }
                        if let models = settings.catalogs[source], !models.isEmpty {
                            Menu("Choose…") {
                                ForEach(models) { entry in Button(entry.name) { model = entry.id } }
                            }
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
            }
            if let message { Text(message).settingsNote() }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Continue") { if let draft { submit(draft) } }
                    .keyboardShortcut(.defaultAction).disabled(draft == nil)
            }
        }
        .onAppear {
            if item == .fish {
                model = settings.assistant.fishVoice
            } else if task == .cleanup, case .api(let provider) = item {
                model = settings.cleanup.model(for: provider)
                address = settings.cleanup.address(for: provider)
            } else {
                address = settings.assistant.localAddress
                if let source { model = settings.assistant.model(for: source) }
            }
        }
        .onChange(of: message) { _, value in
            if let value { AccessibilityNotification.Announcement(value).post() }
        }
        .onChange(of: address) {
            loading = false; message = nil
        }
        .padding(Look.Space.x24).frame(width: 390)
    }
}

func modelLoadFailure(_ error: any Error) -> String {
    if case AssistantError.badKey = error { return "Key rejected. Replace the key in Connections." }
    return "Couldn’t load models. Try again or enter a model ID."
}
