import MorseModels
import SwiftUI

/// The CLI owns the Google sign-in. Disconnecting forgets the model in Morse
/// without signing the user out of Antigravity in other apps.
struct AntigravityAccountField: View {
    private enum Request { case connect, signIn }
    @Bindable var settings: AssistantSettings
    @State private var request: Request?
    @State private var problem: AntigravityError?
    @State private var message: String?

    private var models: [ProviderModel]? { settings.antigravityModels }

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
                        settings.disconnectAntigravity()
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
        .onDisappear { request = nil }
        .onChange(of: settings.cloudModel) {
            if !settings.cloudModel.isEmpty { message = nil }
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
        let revision = settings.selectionRevision
        func current() -> Bool {
            !Task.isCancelled && request == action && settings.connection == .antigravity
                && settings.selectionRevision == revision
        }
        defer { if !Task.isCancelled && request == action { request = nil } }
        do {
            if action == .signIn {
                try await settings.providers.antigravity.signIn()
                guard current() else { return }
                problem = nil
                request = .connect
                return
            }
            let list = try await settings.providers.models(for: .antigravity)
            guard current() else { return }
            problem = nil
            let removed = settings.reconcileModels(list, for: .antigravity)
            if list.isEmpty {
                message = "This account has no available models."
            } else if removed {
                message = "The previous model is unavailable. Choose another model."
            }
        } catch {
            guard current() else { return }
            if let failure = error as? AntigravityError, failure != .launch {
                problem = failure
                settings.disconnectAntigravity()
                if failure == .signIn {
                    if action == .signIn { message = "Couldn’t sign in. Try again." }
                } else if failure != .missing {
                    message = failure.localizedDescription
                }
            } else {
                message = action == .signIn ? "Couldn’t sign in. Try again." : "Couldn’t load models. Try again."
            }
        }
    }
}
