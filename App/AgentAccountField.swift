import MorseModels
import SwiftUI

private let claudeHelp = URL(string: "https://code.claude.com/docs/en/quickstart")!  // network-ok: Browser link.
private let antigravityHelp = URL(string: "https://antigravity.google/docs/cli/getting-started/")!  // network-ok: Link.

struct AgentAccountField: View {
    let settings: ProviderSettings
    let item: ProviderItem
    var compact = false
    var connected: (() -> Void)? = nil
    @State private var request: Request?
    @State private var message: String?
    private enum Request { case check, signIn }

    private var signedIn: Bool { settings.hasAgentLogin(item) }

    @ViewBuilder private var instructions: some View {
        if item == .codex {
            Text(
                "Codex uses the CLI’s ChatGPT plan or credits. OpenAI receives your question, recent conversation and front window text. Pictures are optional. Your audio stays on this Mac. Codex includes its global instructions."
            ).settingsNote()
        } else if item == .claudeCode {
            Text(
                "Claude Code uses its default profile. Your question and recent conversation go to Claude as text. Usage can cost credits even with a subscription. Your screen and audio stay on this Mac."
            ).settingsNote()
        } else {
            Text(
                "Google receives your question and recent conversation as text under the CLI’s current account. Antigravity can save chats even when Morse history is off. Your screen and audio stay on this Mac."
            ).settingsNote()
        }
        Text(
            "End your conversation before changing accounts outside Morse. A follow-up can send earlier exchanges to the new account."
        ).settingsNote()
        if settings.problem(item) == "Not installed" {
            if item == .codex {
                Text("Install the Codex CLI, then run `codex login` in Terminal.").textSelection(.enabled)
            } else if item == .claudeCode {
                Link("Install Claude Code", destination: claudeHelp)
            } else {
                Link("Install Antigravity CLI", destination: antigravityHelp)
            }
        } else if settings.problem(item) == "Sign in again" {
            if item == .codex {
                Text("Run `codex login` in Terminal and sign in with ChatGPT.").textSelection(.enabled)
            } else if item == .claudeCode {
                Text("To sign in, run `claude auth login` in Terminal.").textSelection(.enabled)
            } else {
                Button("Continue with Google") { request = .signIn }.reviewButton().disabled(request != nil)
            }
        }
    }

    var body: some View {
        if !compact || !signedIn { instructions }
        HStack(spacing: Look.Space.x8) {
            if let request {
                ProgressView().controlSize(.small)
                if request == .signIn {
                    Text("Continue in your browser")
                } else {
                    Text(signedIn ? "Loading models…" : "Checking sign-in…")
                }
                Button("Cancel") { self.request = nil }.reviewButton()
            } else if signedIn {
                if compact {
                    Text("Signed in on this Mac").font(Look.callout).foregroundStyle(Look.windowHint)
                    Spacer(minLength: 0)
                }
                Button("Load models") { request = .check }.reviewButton()
                    .accessibilityLabel("Load \(item.name) models")
            } else {
                Button("Check sign-in") { request = .check }.reviewButton()
                    .accessibilityLabel("Check \(item.name) sign-in")
            }
        }
        .task(id: request) {
            guard let request, let source = settings.connection(item), !AppDefaults.snapshotting else { return }
            message = nil
            defer { if !Task.isCancelled { self.request = nil } }
            do {
                if request == .signIn {
                    try await settings.signInToAntigravity()
                } else {
                    try await settings.load(source)
                }
                if settings.catalogs[source]?.isEmpty == true {
                    message = "This account has no available models."
                } else {
                    message = "Models are ready in Settings → Assistant."
                    connected?()
                }
            } catch {
                if !Task.isCancelled { message = settings.problem(item) ?? "Couldn’t check sign-in. Try again." }
            }
        }
        if let message {
            Text(message).settingsNote()
                .onAppear { AccessibilityNotification.Announcement(item.name + ". " + message).post() }
        }
    }
}
