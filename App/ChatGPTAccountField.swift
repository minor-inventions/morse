import AppKit
import MorseModels
import SwiftUI

struct ChatGPTAccountField: View {
    @Bindable var settings: AssistantSettings
    @State private var accounts: [ChatGPTAccount] = []
    @State private var login: Task<Void, Never>?
    @State private var signingOut = false
    @State private var message: String?
    @State private var welcome = false
    @AppStorage("chatGPTPlanExplained", store: AppDefaults.shared) private var explained = false

    private var selected: ChatGPTAccount? { settings.chatGPTID == nil ? nil : settings.chatGPTAccount }

    var body: some View {
        HStack {
            if login != nil {
                LabeledContent("Continue in your browser") {
                    ProgressView().controlSize(.small)
                    Button("Cancel") { login?.cancel() }
                }
            } else if signingOut {
                LabeledContent("Signing out") { ProgressView().controlSize(.small) }
            } else if accounts.isEmpty {
                Button("Continue with ChatGPT") { signIn(nil) }
            } else {
                LabeledContent("Account") {
                    Menu(selected?.label ?? "Choose an account") {
                        ForEach(accounts) { account in
                            Button(account.status == .signedOut ? "Sign in to \(account.label)" : account.label) {
                                if account.status != .signedOut {
                                    message = nil
                                    settings.chooseChatGPT(account)
                                } else {
                                    signIn(account.id)
                                }
                            }
                        }
                        Divider()
                        Button("Add account…") { signIn(nil) }
                        if let selected, selected.status == .ready || selected.status == .denied {
                            Button("Sign in again…") { signIn(selected.id) }
                        }
                    }
                    .fixedSize()
                    if let selected { Button("Sign out") { signOut(selected) } }
                }
            }
        }
        .task(id: settings.chatGPTAccount) { await reload() }
        .onDisappear { login?.cancel() }
        .alert("Using your ChatGPT plan", isPresented: $welcome) {
            Button("Continue") { explained = true }
        } message: {
            Text("Eligible answers use your ChatGPT plan or credits. You can review limits in ChatGPT settings.")
        }

        if let message { Text(message).settingsNote() }
        if settings.accountIssue == .signIn { Text("Sign in again from the Account menu.").settingsNote() }
        if selected == nil {
            Text("Morse saves your email and tokens in this Mac’s Keychain. Signing out removes the tokens.")
                .settingsNote()
        }
        if let selected, selected.status == .needsPermission {
            Text("Signed in without plan access. Enable it here or choose a different provider.").settingsNote()
            Button("Enable ChatGPT plan access") { signIn(selected.id) }.disabled(login != nil)
        } else if selected?.status == .denied {
            Text(
                "This account or workspace didn’t allow plan access. Choose another account or sign in again after access changes."
            ).settingsNote()
        } else if let selected {
            if selected.status == .limited {
                Text("ChatGPT reached a usage limit. Check your usage before resuming.").settingsNote()
            } else {
                AssistantModelField(
                    settings: settings, connection: settings.connection, modelID: $settings.cloudModel
                )
                .id(settings.connection)
            }
            let label = settings.isOn ? "Using ChatGPT plan" : "ChatGPT plan"
            LabeledContent(selected.status == .limited ? "ChatGPT plan paused" : label) {
                Link("Manage usage", destination: URL(string: "https://chatgpt.com/settings/usage")!)
                if selected.status == .limited {
                    Button("Resume") { resume(selected) }.disabled(login != nil)
                }
            }
        }
    }

    private func reload() async {
        let profiles = await settings.providers.chatGPT.profiles(settings.chatGPTIDs)
        if !Task.isCancelled { accounts = profiles }
    }

    private func resume(_ account: ChatGPTAccount) {
        message = nil
        Task {
            do {
                try await settings.providers.chatGPT.resume(account.id)
            } catch {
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
                let account = try await settings.providers.chatGPT.signIn(
                    hostID: settings.chatGPTHostID, returning: id, open: { NSWorkspace.shared.open($0) })
                guard !Task.isCancelled, settings.brain == .cloud, settings.cloud == .chatGPT else { return }
                settings.chooseChatGPT(account)
                welcome = account.status == .ready && !explained
            } catch {
                if !Task.isCancelled {
                    message =
                        (error as? ChatGPTError)?.localizedDescription ?? "Couldn’t sign in to ChatGPT. Try again."
                }
            }
        }
    }

    private func signOut(_ account: ChatGPTAccount) {
        signingOut = true
        message = nil
        settings.chooseChatGPT(nil)
        Task {
            defer { signingOut = false }
            do {
                let revoked = try await settings.providers.chatGPT.signOut(account.id)
                if !revoked {
                    message = "Signed out on this Mac. Disconnect Morse in ChatGPT settings to confirm sign-out there."
                }
            } catch {
                message = "Couldn’t remove the session from Keychain. Try signing out again."
            }
            await reload()
        }
    }
}
