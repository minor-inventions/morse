import MorseDecide
import MorseModels
import MorseSpeech
import SwiftUI

struct ConnectionDetail: View {
    let model: AppModel
    let item: ProviderItem
    let show: (ProviderItem?) -> Void
    @State private var key = ""
    @State private var address = ""
    @State private var message: String?
    @State private var confirm: Change?
    @State private var loading = false
    private enum Change: String {
        case remove = "Remove key", replace = "Replace key", disconnect = "Disconnect", server = "Change server"
    }

    private var settings: ProviderSettings { model.providers }
    private var saved: Bool { settings.hasKey(item) }
    private var uses: [String] {
        if item == .exa && model.assistantMayAct && saved { return ["Web search"] }
        return settings.usedFor(item) + decisionUse
    }
    /// Everything this key's replacement or removal would change.
    private var keyUses: [String] { settings.usingSameKey(as: item) + decisionUse }
    /// The decision model reads its key from a Keychain item; any row saving into that item is its key.
    private var decisionUse: [String] {
        let decisions = DecisionModel.saved(in: AppDefaults.shared).provider?.keyAccount
        let shared = model.assistantMayAct && decisions != nil && settings.keyAccount(for: item) == decisions
        return shared ? ["Decision model"] : []
    }
    private var attribution: String {
        uses.isEmpty ? "No assignments. Available for \(item.purpose)." : uses.joined(separator: ", ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Look.Space.x16) {
            HStack {
                ProviderMark(item: item)
                if item.isServer { Text(settings.title(item)).font(Look.rowTitle) }
                ConnectionStatus(settings: settings, item: item)
            }
            if item.agent {
                AgentAccountField(settings: settings, item: item) {
                    if MainWindow.settings.startedFromTask { show(item) }
                }
                if settings.configured.contains(item) {
                    Button("Disconnect…", role: .destructive) { confirm = .disconnect }
                        .settingsLink()
                        .accessibilityLabel("Disconnect \(item.name)")
                }
            } else if item == .local {
                Button("Server and model…") { MainWindow.settings.push(.editor(.assistant, item)) }.reviewButton()
            } else if case .chatGPT = item {
                ChatGPTAccountField(model: model, item: item, show: show)
            } else {
                keyEditor
            }
            if let message { Text(message).settingsNote() }
            Hairline()
            VStack(alignment: .leading, spacing: Look.Space.x6) {
                Text("Used for").font(Look.sectionLabel).foregroundStyle(Look.windowHint)
                Text(attribution)
            }
            if item.cloud == .chatGPT && settings.profile(item)?.status == .ready
                || !settings.recommended(from: item).isEmpty
            {
                Button("Use \(item.name) defaults…") { MainWindow.settings.push(.defaults(item)) }.reviewButton()
            }
            if case .api(let provider) = item, !editingAddress, provider.api == .openAIChat,
                settings.canUse(provider), provider.models.isEmpty
            {
                Button("Choose cleanup model…") { MainWindow.settings.push(.editor(.cleanup, item)) }.settingsLink()
            }
        }
        .onChange(of: message) { _, value in
            if let value { AccessibilityNotification.Announcement(value).post() }
        }
        .alert(
            confirm?.rawValue ?? "",
            isPresented: Binding(
                get: { confirm != nil }, set: { if !$0 { confirm = nil } }
            ), presenting: confirm
        ) { change in
            Button(change.rawValue, role: change == .disconnect || change == .remove ? .destructive : nil) {
                changeConnection(change)
            }
            Button("Cancel", role: .cancel) {}
        } message: { change in
            Text(consequences(change))
        }
    }

    private func consequences(_ change: Change) -> String {
        // Moving Cleanup's server changes no key, so it never affects the decision model.
        let affected =
            switch change {
            case .replace, .remove: keyUses
            case .server: settings.usedFor(item)
            case .disconnect: uses
            }
        let scope = affected.isEmpty ? "" : "Affects " + affected.joined(separator: ", ") + ". "
        switch change {
        case .server:
            return scope + "Dictations that need cleanup will go to \(address). A saved key for that host will be used."
        case .replace: return scope + "Future requests will use the new key. This can change which account is billed."
        case .remove: return scope + "Morse won’t switch to another account automatically."
        case .disconnect: return scope + "Morse will forget this model. The agent stays signed in on this Mac."
        }
    }

    @ViewBuilder private var keyEditor: some View {
        if case .api(let provider) = item {
            if let note = provider.note { Text(note).settingsNote() }
            if provider.editableAddress {
                HStack {
                    TextField("Server", text: $address)
                        .onAppear { address = model.cleanup.address(for: provider) }
                        .onChange(of: address) {
                            key = ""; message = nil
                        }
                    Button("Save address") {
                        if uses.contains("Cleanup") { confirm = .server } else { changeConnection(.server) }
                    }.reviewButton().disabled(
                        CleanupSettings.server(at: address) == nil
                            || (address == model.cleanup.address(for: provider) && settings.configured.contains(item))
                    )
                    .accessibilityLabel("Save \(item.name) address")
                }
            }
            if !settings.cleanup.needsKey(for: provider) { Text("A key is optional for this server.").settingsNote() }
        } else if item == .fish {
            Text(
                "Fish Audio receives answer text to speak. Choose a voice in Settings → Voice. If the service fails, this Mac speaks."
            ).settingsNote()
        } else if item == .exa {
            Text("Only search words go to Exa. Without a key, search opens in your browser.").settingsNote()
        }
        if !editingAddress {
            SecureField("API key", text: $key, prompt: Text(saved ? "Paste a replacement key" : "Paste your key"))
            HStack {
                Button(saved ? "Replace key…" : "Save key") {
                    if saved || !keyUses.isEmpty {
                        confirm = .replace
                    } else {
                        changeConnection(.replace)
                    }
                }.reviewButton().disabled(key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityLabel((saved ? "Replace " : "Save ") + item.name + " key")
                if saved {
                    Button("Remove key…", role: .destructive) { confirm = .remove }
                        .settingsLink()
                        .accessibilityLabel("Remove \(item.name) key")
                }
            }
            if saved, let source = settings.connection(item) {
                Button("Load models") { loading = true }.reviewButton().disabled(loading)
                    .accessibilityLabel("Load \(item.name) models")
                    .task(id: loading) {
                        guard loading, !AppDefaults.snapshotting else { return }
                        defer { loading = false }
                        do {
                            try await settings.load(source)
                            message = "Models are ready to use in Settings."
                        } catch {
                            if !Task.isCancelled { message = modelLoadFailure(error) }
                        }
                    }
            }
        }
    }

    private var editingAddress: Bool {
        guard case .api(let provider) = item, provider.editableAddress else { return false }
        return CleanupSettings.server(at: address) == nil || address != model.cleanup.address(for: provider)
    }

    private func changeConnection(_ change: Change) {
        do {
            switch change {
            case .server:
                if case .api(let provider) = item {
                    model.cleanup.setAddress(address, for: provider)
                    address = model.cleanup.address(for: provider)
                }
            case .replace, .remove:
                try settings.saveKey(change == .remove ? nil : key, for: item)
                key = ""
                if change == .replace && MainWindow.settings.startedFromTask {
                    show(item)
                }
            case .disconnect:
                settings.disconnect(item)
                show(nil)
            }
            message = nil
        } catch {
            message = "Couldn’t update this key in Keychain. Try again."
        }
    }
}
