import MorseModels
import MorseSpeech
import SwiftUI

struct ConnectionDetail: View {
    let model: AppModel
    let item: ProviderItem
    let show: (_ connected: ProviderItem, _ known: Bool) -> Void
    @State private var key = ""
    @State private var address = ""
    @State private var message: String?
    @State private var confirm: Change?
    @State private var loading = false
    private enum Change: String {
        case remove = "Remove key", replace = "Replace key", server = "Change server"
    }

    private var settings: ProviderSettings { model.providers }
    private var saved: Bool { settings.hasKey(item) }
    private var uses: [String] { settings.usedFor(item) }
    /// Everything this key's replacement or removal would change.
    private var keyUses: [String] { settings.usingSameKey(as: item) }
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
            Hairline()
            VStack(alignment: .leading, spacing: Look.Space.x6) {
                Text("Used for").font(Look.sectionLabel).foregroundStyle(Look.windowHint)
                Text(attribution)
            }
            if case .chatGPT = item {
                ChatGPTAccountField(model: model, item: item, show: show)
            } else if item == .claudeCLI {
                Text("Check your Claude Code sign-in and available models without sending anything you said.")
                    .settingsNote()
                Button("Check Claude Code…") { MainWindow.settings.push(.editor(.polish, item)) }
                    .settingsLink()
            } else {
                keyEditor
            }
            if let message { Text(message).settingsNote() }
            if item.isChatGPT && settings.profile(item)?.status == .ready
                || !settings.recommended(from: item).isEmpty
            {
                Button("Use \(item.name) for…") { MainWindow.settings.push(.defaults(item)) }.morseButton()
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
            Button(change.rawValue, role: change == .remove ? .destructive : nil) {
                changeConnection(change)
            }
            Button("Cancel", role: .cancel) {}
        } message: { change in
            Text(consequences(change))
        }
    }

    private func consequences(_ change: Change) -> String {
        let affected =
            switch change {
            case .replace, .remove: keyUses
            case .server: settings.usedFor(item)
            }
        let scope = affected.isEmpty ? "" : "Affects " + affected.joined(separator: ", ") + ". "
        switch change {
        case .server:
            let cleanup =
                affected.contains("Cleanup")
                ? "Dictations that need cleanup will go to \(address). A saved key for that host will be used. " : ""
            let meetings = affected.contains("Meeting summaries") ? "Meeting summaries go back to this Mac." : ""
            return scope + cleanup + meetings
        case .replace: return scope + "Future requests will use the new key. This can change which account is billed."
        case .remove:
            return scope + (settings.summariesNeedKey(of: item) ? "Meeting summaries go back to this Mac. " : "")
                + "Morse won’t switch to another account automatically."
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
                        if !uses.isEmpty { confirm = .server } else { changeConnection(.server) }
                    }.morseButton().disabled(
                        CleanupSettings.server(at: address) == nil
                            || (address == model.cleanup.address(for: provider) && settings.configured.contains(item))
                    )
                    .accessibilityLabel("Save \(item.name) address")
                }
            }
            if !settings.cleanup.needsKey(for: provider) { Text("A key is optional for this server.").settingsNote() }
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
                }.morseButton().disabled(key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityLabel((saved ? "Replace " : "Save ") + item.name + " key")
                if saved {
                    Button("Remove key…", role: .destructive) { confirm = .remove }
                        .settingsLink()
                        .accessibilityLabel("Remove \(item.name) key")
                }
            }
            if saved, let source = settings.connection(item) {
                Button("Load models") { loading = true }.morseButton().disabled(loading)
                    .accessibilityLabel("Load \(item.name) models")
                    .task(id: loading) {
                        guard loading, !AppDefaults.snapshotting else { return }
                        defer { loading = false }
                        do {
                            try await settings.load(source)
                            message = "Models are ready to use in Settings."
                        } catch {
                            if !Task.isCancelled { message = modelLoadFailure(error, from: source) }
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
            let known = settings.configured.contains(item)
            switch change {
            case .server:
                if case .api(let provider) = item {
                    model.cleanup.setAddress(address, for: provider)
                    address = model.cleanup.address(for: provider)
                    // Nothing more to fill in, as after saving a key.
                    if settings.canUse(provider) { show(item, known) }
                }
            case .replace, .remove:
                try settings.saveKey(change == .remove ? nil : key, for: item)
                key = ""
                if change == .replace { show(item, known) }
            }
            message = nil
        } catch {
            message = "Couldn’t update this key in Keychain. Try again."
        }
    }
}
