import MorseChatGPT
import SafariServices
import SwiftUI

struct AccountView: View {
    let session: Session
    @Bindable var chat: ChatGPT
    @Environment(\.dismiss) private var dismiss
    @State private var login: Login?
    @State private var work: Task<Void, Never>?
    @State private var message = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if chat.signedIn, let account = chat.account {
                        Text(account.name)
                        if account.status == .ready {
                            if !chat.models.isEmpty {
                                Picker("Model", selection: $chat.model) {
                                    ForEach(chat.models, id: \.slug) { entry in
                                        Text(entry.displayName ?? entry.slug).tag(entry.slug)
                                    }
                                }
                            } else if work == nil {
                                Button("Load models") { perform { try await chat.loadModels() } }
                            }
                        } else if account.status == .limited {
                            Text(ChatGPT.message(ChatGPTError.usageLimit))
                            Button("Resume") {
                                perform {
                                    try await chat.resume()
                                    try await chat.loadModels()
                                }
                            }
                        } else {
                            Text("Allow Morse to use your ChatGPT plan to continue.")
                            connect
                        }
                        Button("Sign out", role: .destructive) {
                            perform {
                                if try await !chat.signOut() {
                                    message = "Signed out on this iPhone. Disconnect Morse in ChatGPT settings too."
                                }
                            }
                        }
                    } else {
                        connect
                    }
                } footer: {
                    Text(
                        "Morse uses your ChatGPT plan. It sends what you ask and, while it works in an app, what’s on that screen."
                    )
                }
                if !session.history.isEmpty {
                    Button("Clear recent requests", role: .destructive) { session.clear() }
                }
                if work != nil { ProgressView() }
                if !message.isEmpty { Text(message) }
            }
            .disabled(work != nil)
            .navigationTitle("ChatGPT")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() }.disabled(work != nil) }
            .interactiveDismissDisabled(work != nil)
            .onAppear {
                if chat.account?.status == .ready { perform { try await chat.loadModels() } }
            }
            .sheet(
                item: $login,
                onDismiss: {
                    if signingIn { work?.cancel() }
                }
            ) { attempt in
                Browser(url: attempt.url) { login = nil }
                    .ignoresSafeArea()
            }
        }
    }

    @State private var signingIn = false
    private var connect: some View {
        Button("Continue with ChatGPT") {
            perform {
                signingIn = true
                defer { signingIn = false; login = nil }
                try await chat.signIn { url in
                    guard !Task.isCancelled else { return false }
                    login = Login(url: url)
                    return true
                }
                signingIn = false
                login = nil
                try await chat.loadModels()
            }
        }
    }

    private func perform(_ operation: @escaping @MainActor () async throws -> Void) {
        guard work == nil else { return }
        message = ""
        work = Task {
            defer { work = nil }
            do { try await operation() } catch { if !Task.isCancelled { message = ChatGPT.message(error) } }
        }
    }
}

private struct Login: Identifiable {
    let id = UUID()
    let url: URL
}

// Keep Morse's one-shot loopback listener in the foreground while Safari handles authentication.
private struct Browser: UIViewControllerRepresentable {
    let url: URL
    let done: () -> Void

    func makeCoordinator() -> Delegate { Delegate(done: done) }
    func makeUIViewController(context: Context) -> SFSafariViewController {
        let browser = SFSafariViewController(url: url)
        browser.delegate = context.coordinator
        return browser
    }
    func updateUIViewController(_ controller: SFSafariViewController, context: Context) {}

    final class Delegate: NSObject, SFSafariViewControllerDelegate {
        let done: () -> Void
        init(done: @escaping () -> Void) { self.done = done }
        func safariViewControllerDidFinish(_ controller: SFSafariViewController) { done() }
    }
}
