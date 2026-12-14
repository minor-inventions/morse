import MorseModels
import SwiftUI

/// API and local servers keep working when they don't implement model discovery.
struct AssistantModelField: View {
    let settings: AssistantSettings
    let connection: ProviderConnection?
    @Binding var modelID: String
    var suggestion = ""
    @State private var models: [ProviderModel] = []
    @State private var loading = false
    @State private var message: String?
    @State private var request = 0

    var body: some View {
        HStack {
            TextField("Model", text: $modelID, prompt: Text(suggestion))
            if !models.isEmpty {
                Menu("Choose…") {
                    ForEach(models) { item in
                        Button(item.name) { modelID = item.id }
                    }
                }
                .fixedSize()
            }
            if loading {
                ProgressView().controlSize(.small)
            } else if !models.isEmpty {
                Button {
                    request += 1
                } label: {
                    Label("Refresh models", systemImage: "arrow.clockwise").labelStyle(.iconOnly)
                }
                .help("Refresh models")
            } else {
                Button("Load models") { request += 1 }
                    .disabled(connection == nil || (settings.brain == .cloud && !settings.hasKey))
            }
        }
        .task(id: request) {
            guard let connection, request > 0, !AppDefaults.snapshotting else { return }
            loading = true
            message = nil
            defer { loading = false }
            do {
                let found = try await settings.providers.models(for: connection)
                guard !Task.isCancelled, connection == settings.connection else { return }
                models = found
                if found.isEmpty { message = "No models listed. Enter a model ID." }
            } catch {
                guard !Task.isCancelled, connection == settings.connection else { return }
                if let failure = error as? AssistantError, failure != .cutOff {
                    message = failure.spoken(provider: connection.name)
                } else {
                    message = "Couldn’t load models. Enter a model ID."
                }
            }
        }
        if let message { Text(message).settingsNote() }
    }
}

struct AssistantKeyField: View {
    let settings: AssistantSettings
    let provider: AssistantSettings.Cloud
    @State private var key = ""
    @State private var error: String?

    var body: some View {
        if settings.hasKey {
            LabeledContent("API key") {
                Text("Uses the \(provider.name) key in your Keychain").foregroundStyle(Look.quiet)
            }
        } else {
            HStack {
                SecureField("API key", text: $key, prompt: Text("Paste your key")).onSubmit { save() }
                Button("Save") { save() }.disabled(key.isEmpty)
            }
            .onDisappear { save() }
            if let error { Text(error).foregroundStyle(.red) }
        }
    }

    private func save() {
        guard !key.isEmpty else { return }
        do {
            try settings.setKey(key, for: provider)
            key = ""
            error = nil
        } catch {
            self.error = "Couldn’t save this key in Keychain."
        }
    }
}
