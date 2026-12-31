import AppKit
import MorseModels
import SwiftUI

let planUsage = URL(string: "https://chatgpt.com/settings/usage")!  // network-ok: Browser link.

struct ChatGPTAccountField: View {
    let model: AppModel
    private var settings: ProviderSettings { model.providers }
    @State private var restoring = false
    let item: ProviderItem
    let show: (_ connected: ProviderItem, _ known: Bool) -> Void
    var compact = false
    @State private var login: Task<Void, Never>?
    @State private var message: String?
    @State private var confirm = false
    @State private var loading = false
    private var accounts: ChatGPTAccounts { settings.accounts.providers.chatGPT }

    var body: some View {
        let account = settings.profile(item)
        VStack(alignment: .leading, spacing: Look.Space.x12) {
            if !compact {
                if let account {
                    HStack(spacing: Look.Space.x12) {
                        Text(settings.accountLabel(account)).textSelection(.enabled)
                        Spacer(minLength: 0)
                        if account.status != .signedOut, login == nil { signOutButton(account) }
                    }
                }
                Text(
                    "Cleanup and meeting summaries can use your ChatGPT plan or credits. No API key needed. Morse saves its own sign-in in Keychain. Signing out here leaves ChatGPT and Codex signed in."
                ).settingsNote()
            }
            if let login {
                HStack {
                    ProgressView().controlSize(.small)
                    Text("Continue in your browser")
                    Button("Cancel") { login.cancel() }.morseButton()
                }
            } else if let account {
                accountControls(account)
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: Look.Space.x12) {
                        connect
                        if compact { Text("No API key needed").settingsNote() }
                    }.fixedSize()
                    VStack(alignment: .leading, spacing: Look.Space.x6) {
                        connect
                        if compact { Text("No API key needed").settingsNote() }
                    }
                }
            }
            if let message { Text(message).settingsNote() }
        }
        .onDisappear { login?.cancel() }
        .onChange(of: message) { _, value in
            if let value { AccessibilityNotification.Announcement("ChatGPT. " + value).post() }
        }
        .alert("Resume using this account?", isPresented: $restoring) {
            Button("Continue") {
                if let account = settings.profile(item) {
                    if account.status == .limited { resume(account.id) } else { signIn(account.id) }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(restoration)
        }
    }

    @ViewBuilder private func accountControls(_ account: ChatGPTAccount) -> some View {
        if account.status == .ready {
            let loaded = settings.catalogs[.chatGPT(account.id)] != nil
            HStack(spacing: Look.Space.x12) {
                Button(loaded ? "Refresh models" : "Load models") { loading = true }
                    .morseButton()
                    .accessibilityLabel(loaded ? "Refresh ChatGPT models" : "Load ChatGPT models")
                    .disabled(loading)
                    .task(id: loading) {
                        guard loading, !AppDefaults.snapshotting else { return }
                        defer { loading = false }
                        do {
                            try await settings.load(.chatGPT(account.id))
                            message = "Models are ready to use in Settings."
                        } catch {
                            if !Task.isCancelled { message = "Couldn’t load models. Try again." }
                        }
                    }
                if loading { ProgressView().controlSize(.small) }
                Link("Manage usage", destination: planUsage).settingsLink()
            }
        } else {
            if account.status == .limited {
                // OpenAI's wording: developers.openai.com/siwc/ui-ux-guidelines
                VStack(alignment: .leading, spacing: Look.Space.x4) {
                    Text("Usage limit reached").font(Look.rowTitle)
                    Text("Review your plan or this app’s limit in ChatGPT settings.").settingsNote()
                }
                Button("Resume") {
                    if resumes { restoring = true } else { resume(account.id) }
                }
                .morseButton()
                .accessibilityLabel("Resume ChatGPT")
            } else {
                if account.status == .denied {
                    Text("This account or workspace didn’t allow plan access. Sign in again after access changes.")
                        .settingsNote()
                }
                Button(account.status == .needsPermission ? "Enable ChatGPT plan access" : "Sign in again") {
                    if resumes { restoring = true } else { signIn(account.id) }
                }.morseButton().accessibilityLabel(
                    account.status == .needsPermission ? "Enable ChatGPT plan access" : "Sign in to ChatGPT again")
            }
            if account.status != .signedOut {
                HStack(spacing: Look.Space.x12) {
                    Link("Manage usage", destination: planUsage).settingsLink()
                    if compact { signOutButton(account) }
                }
            }
        }
    }

    private func signOutButton(_ account: ChatGPTAccount) -> some View {
        Button("Sign out…", role: .destructive) { confirm = true }
            .settingsLink().fixedSize()
            .accessibilityLabel("Sign out of ChatGPT")
            .alert("Sign out of \(account.label)?", isPresented: $confirm) {
                Button("Sign out", role: .destructive) { signOut(account) }
                Button("Cancel", role: .cancel) {}
            } message: {
                let uses = settings.usedFor(item)
                Text(
                    (uses.isEmpty ? "" : "Used for " + uses.joined(separator: " and ") + ". ")
                        + (uses.contains("Meeting summaries") ? "Meeting summaries go back to this Mac. " : "")
                        + "Morse won’t switch to another account automatically.")
            }
    }

    private var connect: some View {
        Button("Continue with ChatGPT") { signIn(nil) }.morseButton(primary: true).fixedSize()
    }

    private var resumes: Bool {
        !settings.usedFor(item).isEmpty && settings.profile(item)?.status != .ready
    }

    private var restoration: String {
        guard settings.connection(item) != nil, resumes else { return "" }
        let uses = settings.usedFor(item)
        let sent = [
            uses.contains("Cleanup") ? "Dictations that need cleanup" : nil,
            uses.contains("Meeting summaries") ? "The text of future meetings" : nil,
        ].compactMap { $0 }
        return sent.map { $0 + " will go to OpenAI using this ChatGPT plan or credits." }.joined(separator: " ")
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
        let known = settings.configured
        login = Task {
            defer { login = nil }
            do {
                let account = try await accounts.signIn(
                    hostID: settings.accounts.chatGPTHostID, returning: id, open: { NSWorkspace.shared.open($0) })
                guard !Task.isCancelled else { return }
                show(.chatGPT(account.id), known.contains(.chatGPT(account.id)))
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
                let revoked = try await settings.signOut(account.id)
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
