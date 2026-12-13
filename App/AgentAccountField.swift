import MorseModels
import SwiftUI

/// Disconnecting forgets the model in Morse and leaves the installed agent signed in.
struct AgentAccountField: View {
    private enum Request { case connect, googleSignIn }
    private enum Problem { case missing, signIn }
    @Bindable var settings: AssistantSettings
    let connection: ProviderConnection
    @State private var request: Request?
    @State private var problem: Problem?
    @State private var message: String?

    private var models: [ProviderModel]? { settings.agentModels }
    private var name: String { connection == .antigravity ? "Antigravity CLI" : connection.name }

    var body: some View {
        HStack {
            if let request {
                LabeledContent(
                    request == .googleSignIn ? "Continue in your browser" : "Loading \(connection.name) models"
                ) {
                    ProgressView().controlSize(.small)
                    Button("Cancel") { self.request = nil }
                }
            } else if problem == .missing {
                if connection == .claudeCode {
                    Link("Install Claude Code", destination: URL(string: "https://code.claude.com/docs/en/quickstart")!)
                } else {
                    Link(
                        "Install Antigravity CLI",
                        destination: URL(string: "https://antigravity.google/docs/cli/getting-started/")!)
                }
                Spacer()
                Button("Try again") { request = .connect }
            } else if problem == .signIn {
                if connection == .claudeCode {
                    Text("To sign in, run `claude auth login` in Terminal.").textSelection(.enabled)
                    Spacer()
                    Button("Try again") { request = .connect }
                } else {
                    Button("Continue with Google") { request = .googleSignIn }
                }
            } else if models != nil || !settings.cloudModel.isEmpty {
                LabeledContent("\(name) account") {
                    Button("Disconnect") {
                        settings.disconnectAgent()
                        message = nil
                    }
                    .help("Remove the model from Morse and keep the CLI signed in")
                }
            } else {
                Button("Connect \(name)") { request = .connect }
                    .help("Use the account signed in to \(connection.name) on this Mac")
            }
        }
        .onAppear {
            if !settings.cloudModel.isEmpty && !AppDefaults.snapshotting { request = .connect }
        }
        .onDisappear { request = nil }
        .onChange(of: settings.cloudModel) {
            if !settings.cloudModel.isEmpty { message = nil }
        }
        .task(id: request) { [request] in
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
            !Task.isCancelled && request == action && settings.connection == connection
                && settings.selectionRevision == revision
        }
        defer { if !Task.isCancelled && request == action { request = nil } }
        do {
            if action == .googleSignIn {
                guard connection == .antigravity else { return }
                try await settings.providers.antigravity.signIn()
                guard current() else { return }
                problem = nil
                request = .connect
                return
            }
            let list = try await settings.providers.models(for: connection)
            guard current() else { return }
            problem = nil
            let removed = settings.reconcileModels(list, for: connection)
            if list.isEmpty {
                message = "This account has no available models."
            } else if removed {
                message = "The previous model is unavailable. Choose another model."
            }
        } catch {
            guard current() else { return }
            switch error {
            case AntigravityError.missing, ClaudeCodeError.missing: problem = .missing
            case AntigravityError.signIn, ClaudeCodeError.signIn:
                problem = .signIn
                if action == .googleSignIn { message = "Couldn’t sign in. Try again." }
            case is AntigravityError, is ClaudeCodeError:
                problem = nil
                message = error.localizedDescription
            default:
                message = action == .googleSignIn ? "Couldn’t sign in. Try again." : "Couldn’t load models. Try again."
                return
            }
            settings.disconnectAgent()
        }
    }
}
