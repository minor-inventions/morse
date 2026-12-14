import AppKit
import MorseModels
import SwiftUI

private let planUsage = URL(string: "https://chatgpt.com/settings/usage")!  // network-ok: Browser link.

struct ChatGPTAccountField: View {
    let model: AppModel
    private var settings: ProviderSettings { model.providers }
    @State private var restoring = false
    @State private var welcome = false
    @State private var pending: UUID?
    @AppStorage("chatGPTPlanExplained", store: AppDefaults.shared) private var explained = false
    let item: ProviderItem
    let show: (ProviderItem?) -> Void
    @State private var login: Task<Void, Never>?
    @State private var message: String?
    @State private var confirm = false
    @State private var loading = false
    private var accounts: ChatGPTAccounts { settings.assistant.providers.chatGPT }

    var body: some View {
        Text(
            "Eligible answers use your ChatGPT plan or credits. Morse saves your email and tokens in this Mac’s Keychain. Signing out removes the tokens."
        ).settingsNote()
        if let login {
            HStack {
                ProgressView().controlSize(.small)
                Text("Continue in your browser")
                Button("Cancel") { login.cancel() }
            }
        } else if let account = settings.profile(item) {
            if account.status == .limited {
                Text("ChatGPT reached a usage limit. Check your usage before resuming.").settingsNote()
                Button("Resume") {
                    if reactivates { restoring = true } else { resume(account.id) }
                }
                .accessibilityLabel("Resume ChatGPT")
            } else if account.status == .ready {
                Button("Load models") { loading = true }
                    .accessibilityLabel("Load ChatGPT models")
                    .disabled(loading)
                    .task(id: loading) {
                        guard loading, !AppDefaults.snapshotting else { return }
                        defer { loading = false }
                        do {
                            try await settings.load(.chatGPT(account.id))
                            message = "Choose a model under Defaults."
                        } catch {
                            if !Task.isCancelled { message = "Couldn’t load models. Try again." }
                        }
                    }
            }
            if account.status == .denied {
                Text("This account or workspace didn’t allow plan access. Sign in again after access changes.")
                    .settingsNote()
            }
            if account.status != .limited {
                Button(account.status == .needsPermission ? "Enable ChatGPT plan access" : "Sign in again") {
                    if reactivates { restoring = true } else { signIn(account.id) }
                }.accessibilityLabel(
                    account.status == .needsPermission ? "Enable ChatGPT plan access" : "Sign in to ChatGPT again")
            }
            if account.status != .signedOut {
                Link("Manage usage", destination: planUsage)
                Button("Sign out…", role: .destructive) { confirm = true }
                    .accessibilityLabel("Sign out of ChatGPT")
                    .alert("Sign out of \(account.label)?", isPresented: $confirm) {
                        Button("Sign out", role: .destructive) { signOut(account) }
                        Button("Cancel", role: .cancel) {}
                    } message: {
                        Text(
                            (settings.usedFor(item).isEmpty ? "" : "Used for Assistant. ")
                                + "Morse won’t switch to another account automatically.")
                    }
            }
        } else {
            Button("Continue with ChatGPT") { signIn(nil) }
        }
        if let message { Text(message).settingsNote() }
        Color.clear.frame(height: 0).onDisappear { login?.cancel() }
            .onChange(of: message) { _, value in
                if let value { AccessibilityNotification.Announcement("ChatGPT. " + value).post() }
            }
            .alert("Turn Assistant back on?", isPresented: $restoring) {
                Button("Continue") {
                    if let account = settings.profile(item) {
                        if account.status == .limited { resume(account.id) } else { signIn(account.id) }
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(restoration)
            }
            .alert("Using your ChatGPT plan", isPresented: $welcome) {
                Button("Continue") { if let pending { show(.chatGPT(pending)) } }
            } message: {
                Text("Eligible answers use your ChatGPT plan or credits. Review limits with Manage usage.")
            }
    }

    private var reactivates: Bool {
        settings.assistant.selectedItem == item && !settings.assistant.isOn && !settings.assistant.cloudModel.isEmpty
    }

    private var restoration: String {
        guard let source = settings.connection(item) else { return "" }
        let choice = ModelSelection(connection: source, modelID: settings.assistant.cloudModel)
        return ([model.access(for: choice)] + model.activationNotes).joined(separator: "\n\n")
    }

    private func resume(_ id: UUID) {
        Task {
            do { try await accounts.resume(id) } catch {
                message = "Couldn’t resume this account. Try again."
            }
        }
    }

    private func signIn(_ id: UUID?) {
        guard login == nil else { return }
        message = nil
        login = Task {
            defer { login = nil }
            do {
                let account = try await accounts.signIn(
                    hostID: settings.assistant.chatGPTHostID, returning: id, open: { NSWorkspace.shared.open($0) })
                guard !Task.isCancelled else { return }
                if account.status == .ready && !explained {
                    explained = true
                    welcome = true
                    pending = account.id
                } else {
                    show(.chatGPT(account.id))
                }
            } catch {
                if !Task.isCancelled {
                    message =
                        (error as? ChatGPTError)?.localizedDescription ?? "Couldn’t sign in to ChatGPT. Try again."
                }
            }
        }
    }

    private func signOut(_ account: ChatGPTAccount) {
        Task {
            do {
                let revoked = try await accounts.signOut(account.id)
                message =
                    revoked
                    ? "Signed out."
                    : "Signed out on this Mac. Disconnect Morse in ChatGPT settings to confirm sign-out there."
            } catch {
                message = "Couldn’t remove the session from Keychain. Try signing out again."
            }
        }
    }
}
