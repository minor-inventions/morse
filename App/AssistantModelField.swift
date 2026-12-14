import MorseModels
import SwiftUI

/// A model from the account's list, with no implicit choice while it loads.
struct AssistantModelPicker: View {
    let models: [ProviderModel]
    @Binding var modelID: String

    var body: some View {
        Picker("Model", selection: $modelID) {
            if !models.contains(where: { $0.id == modelID }) {
                Text(modelID.isEmpty ? "Choose a model" : modelID).tag(modelID)
            }
            ForEach(models) { Text($0.name).tag($0.id) }
        }
        .disabled(models.isEmpty)
    }
}

/// Scoped to one connection by the parent view.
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

    private var plan: Bool {
        if case .chatGPT = connection { return true }
        return false
    }

    var body: some View {
        HStack {
            if plan {
                AssistantModelPicker(models: models, modelID: $modelID)
            } else {
                TextField("Model", text: $modelID, prompt: Text(suggestion))
                if !models.isEmpty {
                    Menu("Choose…") {
                        ForEach(models) { item in
                            Button(item.name) { modelID = item.id }
                        }
                    }
                    .fixedSize()
                }
            }
            if loading {
                ProgressView().controlSize(.small)
            } else if plan || !models.isEmpty {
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
            guard let connection, plan || request > 0, !AppDefaults.snapshotting else { return }
            loading = true
            message = nil
            defer { loading = false }
            do {
                let found = try await settings.providers.models(for: connection)
                guard !Task.isCancelled, connection == settings.connection else { return }
                models = found
                let removed = settings.reconcileModels(found, for: connection)
                if found.isEmpty {
                    message = plan ? "This account has no available models." : "No models listed. Enter a model ID."
                } else if removed {
                    message = "The previous model is unavailable. Choose another model."
                }
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled, connection == settings.connection else { return }
                if let failure = error as? ChatGPTError {
                    message = failure.localizedDescription
                } else if let failure = error as? AssistantError, failure != .cutOff {
                    message = failure.spoken(provider: connection.name)
                } else {
                    message = plan ? "Couldn’t load models. Try again." : "Couldn’t load models. Enter a model ID."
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
