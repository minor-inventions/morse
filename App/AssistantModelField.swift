import MorseModels
import MorseSpeech
import SwiftUI

/// A draft for choices that permit manual IDs. Leaving the editor never applies the draft.
struct AssistantModelField: View {
    let settings: ProviderSettings
    let task: ProviderTask
    let item: ProviderItem
    let previous: ProviderChoice?
    let submit: (ProviderChoice) -> Void
    @State private var address = ""
    @State private var model = ""

    private var source: ProviderConnection? { settings.connection(item) }

    private var draft: ProviderChoice? {
        let id = model.trimmingCharacters(in: .whitespacesAndNewlines)
        if id.isEmpty { return nil }
        if task == .cleanup, case .api(let provider) = item {
            let choice = ProviderChoice.cleanup(provider, id, address)
            return settings.isValid(choice) ? choice : nil
        }
        guard let source else { return nil }
        let choice = settings.selection(source, model: id)
        return settings.canUse(choice) ? .assistant(choice) : nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Look.Space.x16) {
            Label {
                Text(task.rawValue + " model").font(Look.groupLabel)
            } icon: {
                ProviderMark(item: item)
            }
            if source == .claudeCLI, let path = settings.assistant.claudeCodePath {
                Text(verbatim: path).settingsNote()
                Text("Load models to check your Claude Code sign-in. This sends no task.").settingsNote()
            }
            if source?.usesPublicCatalog != true && source != .claudeCLI { TextField("Model ID", text: $model) }
            if let source, task == .assistant || source.usesPublicCatalog {
                CatalogPicker(
                    settings: settings, source: source, operation: task == .cleanup ? .cleanup : .assistant,
                    model: $model)
            }
            HStack {
                Spacer()
                Button("Cancel") { MainWindow.settings.back() }.morseButton().keyboardShortcut(.cancelAction)
                Button("Continue") { if let draft { submit(draft) } }
                    .morseButton(primary: true).keyboardShortcut(.defaultAction).disabled(draft == nil)
            }
        }
        .onAppear {
            if task == .cleanup, case .api(let provider) = item {
                model = settings.cleanup.model(for: provider)
                address = settings.cleanup.address(for: provider)
            } else if let source {
                model = settings.assistant.model(for: source)
            }
            if let previous { model = previous.id }
        }
    }
}

/// Public catalogs can be large. Search before creating a choice, never
/// preselect the first result or silently substitute another model.
struct CatalogPicker: View {
    let settings: ProviderSettings
    let source: ProviderConnection
    let operation: ProviderModel.Operation
    @Binding var model: String
    @State private var loading = false
    @State private var message: String?

    private var rows: [ProviderModel] {
        settings.models(source, for: operation)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Look.Space.x8) {
            HStack {
                Button("Load models") { loading = true }.morseButton().disabled(loading)
                if loading { ProgressView().controlSize(.small) }
                if !rows.isEmpty {
                    PaperPicker(
                        title: "Choose a model", rows: rows.map { .choice(id: $0.id, name: $0.name) },
                        current: model, search: PaperSearch(prompt: "Search models", noun: "models")
                    ) { pick in
                        if case .choice(let id) = pick, rows.contains(where: { $0.id == id }) { model = id }
                    } label: { open in
                        PaperTrigger(open: open) {
                            HStack(spacing: Look.Space.x6) {
                                Text(rows.first { $0.id == model }?.name ?? "Choose…").font(Look.bodyMedium)
                                    .lineLimit(1).truncationMode(.middle)
                                Image(systemName: "chevron.down").font(Look.caption).foregroundStyle(Look.quiet)
                            }.foregroundStyle(Look.ink)
                        }
                    }
                    .accessibilityLabel("Choose a model")
                }
            }
            if source == .claudeCLI, let method = settings.claudeSignInMethod {
                Text("Claude Code sign-in · \(method)").settingsNote()
            }
            if source.usesPublicCatalog, !model.isEmpty { Text(model).settingsNote() }
            if let message {
                Text(message).settingsNote()
            } else if settings.hasCatalog(source, for: operation) && rows.isEmpty {
                Text("No compatible models available.").settingsNote()
            } else if !model.isEmpty, source.usesPublicCatalog || source == .claudeCLI,
                settings.hasCatalog(source, for: operation),
                !rows.contains(where: { $0.id == model })
            {
                Text("Model unavailable. Choose another model.").settingsNote()
            }
        }
        .task(id: loading) {
            guard loading, !AppDefaults.snapshotting else { return }
            defer { loading = false }
            do {
                try await settings.load(source, for: operation)
                message = nil
            } catch {
                if !Task.isCancelled { message = modelLoadFailure(error) }
            }
        }
        .onChange(of: message) { _, value in
            if let value { AccessibilityNotification.Announcement(value).post() }
        }
    }
}

func modelLoadFailure(_ error: any Error) -> String {
    if case AssistantError.notSetUp(let message) = error { return message }
    if case AssistantError.badKey = error { return "Key rejected. Replace the key in Settings." }
    return "Couldn’t load models. Try again."
}
