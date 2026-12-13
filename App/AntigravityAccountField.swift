import MorseModels
import SwiftUI

/// The CLI owns the Google sign-in. Disconnecting forgets the model in Morse
/// without signing the user out of Antigravity in other apps.
struct AntigravityAccountField: View {
    private enum Request { case connect, signIn }
    @Bindable var settings: AssistantSettings
    @State private var request: Request?
    @State private var models: [ProviderModel]?
    @State private var problem: AntigravityError?
    @State private var message: String?

    var body: some View {
        HStack {
            if let request {
                LabeledContent(request == .signIn ? "Continue in your browser" : "Loading Antigravity models") {
                    ProgressView().controlSize(.small)
                    Button("Cancel") { self.request = nil }
                }
            } else if problem == .missing {
                Link(
                    "Install Antigravity CLI",
                    destination: URL(string: "https://antigravity.google/docs/cli/getting-started/")!)
                Spacer()
                Button("Try again") { request = .connect }
            } else if problem == .signIn {
                Button("Continue with Google") { request = .signIn }
            } else if models != nil || !settings.cloudModel.isEmpty {
                LabeledContent("Antigravity CLI account") {
                    Button("Disconnect") {
                        settings.cloudModel = ""
                        models = nil
                        message = nil
                    }
                    .help("Remove the model from Morse and keep the CLI signed in")
                }
            } else {
                Button("Connect Antigravity CLI") { request = .connect }
                    .help("Use the account signed in to Antigravity on this Mac")
            }
        }
        .onAppear {
            if !settings.cloudModel.isEmpty && !AppDefaults.snapshotting { request = .connect }
        }
        .task(id: request) {
            guard let request, !AppDefaults.snapshotting else { return }
            await load(request)
        }
        if request == nil, models != nil || !settings.cloudModel.isEmpty {
            HStack {
                AssistantModelPicker(models: models ?? [], modelID: $settings.cloudModel)
                Button {
                    request = .connect
                } label: {
                    Label("Refresh models", systemImage: "arrow.clockwise").labelStyle(.iconOnly)
                }
                .help("Refresh models")
            }
        }
        if let message { Text(message).settingsNote() }
    }

    private func load(_ action: Request) async {
        message = nil
        defer { if !Task.isCancelled { request = nil } }
        do {
            if action == .signIn { try await settings.providers.antigravity.signIn() }
            try Task.checkCancellation()
            let list = try await settings.providers.models(for: .antigravity)
            guard !Task.isCancelled, settings.connection == .antigravity else { return }
            models = list
            problem = nil
            let removed = settings.reconcileModels(list, for: .antigravity)
            if list.isEmpty {
                message = "This account has no available models."
            } else if removed {
                message = "The previous model is unavailable. Choose another model."
            }
        } catch {
            guard !Task.isCancelled, settings.connection == .antigravity else { return }
            if let failure = error as? AntigravityError {
                problem = failure
                settings.cloudModel = ""
                models = nil
                if failure != .signIn { message = failure.localizedDescription }
            } else {
                message = action == .signIn ? "Couldn’t sign in. Try again." : "Couldn’t load models. Try again."
            }
        }
    }
}
