import MorseModels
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
        return settings.usedFor(item)
    }
    private var attribution: String {
        uses.isEmpty ? "No assignments. Available for \(item.purpose)." : uses.joined(separator: ", ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                ProviderMark(item: item)
                PageTitle(title: settings.title(item))
            }
            ProviderCard {
                LabeledContent(item.agent ? "Account" : "Connection") {
                    ConnectionStatus(settings: settings, item: item)
                }.frame(minHeight: 44)
            }
            if item.agent {
                AgentAccountField(settings: settings, item: item)
                if settings.configured.contains(item) {
                    Button("Disconnect…", role: .destructive) { confirm = .disconnect }
                        .accessibilityLabel("Disconnect \(item.name)")
                }
            } else if case .chatGPT = item {
                ChatGPTAccountField(model: model, item: item, show: show)
            } else {
                keyEditor
            }
            if let message { Text(message).settingsNote() }
            Text("Used for").font(Look.section).padding(.top, 8)
            Text(attribution).foregroundStyle(Look.quiet)
            Button("Back to defaults") { show(nil) }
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
        let scope = uses.isEmpty ? "" : "Affects \(attribution). "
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
                    }.disabled(
                        CleanupSettings.server(at: address) == nil || address == model.cleanup.address(for: provider)
                    )
                    .accessibilityLabel("Save \(item.name) address")
                }
            }
            if !settings.needsKey(provider) { Text("A key is optional for this server.").settingsNote() }
        } else if item == .fish {
            Text(
                "Fish Audio receives answer text to speak. Choose a voice under Defaults. If the service fails, this Mac speaks."
            ).settingsNote()
        } else if item == .exa {
            Text("Only search words go to Exa. Without a key, search opens in your browser.").settingsNote()
        }
        if !editingAddress {
            SecureField("API key", text: $key, prompt: Text(saved ? "Paste a replacement key" : "Paste your key"))
            HStack {
                Button(saved ? "Replace key…" : "Save key") {
                    if saved || !uses.isEmpty { confirm = .replace } else { changeConnection(.replace) }
                }.disabled(key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityLabel((saved ? "Replace " : "Save ") + item.name + " key")
                if saved {
                    Button("Remove key…", role: .destructive) { confirm = .remove }
                        .accessibilityLabel("Remove \(item.name) key")
                }
            }
            if saved, let source = settings.connection(item) {
                Button("Load models") { loading = true }.disabled(loading)
                    .accessibilityLabel("Load \(item.name) models")
                    .task(id: loading) {
                        guard loading, !AppDefaults.snapshotting else { return }
                        defer { loading = false }
                        do {
                            try await settings.load(source)
                            message = "Choose a model under Defaults."
                        } catch {
                            if !Task.isCancelled { message = "Couldn’t load models. Try again or enter a model ID." }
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
