import MorseModels
import MorseSpeech
import SwiftUI

/// A draft for choices that permit manual IDs. Leaving the editor never applies the draft.
struct ModelField: View {
    let settings: ProviderSettings
    let task: ProviderTask
    let item: ProviderItem
    let previous: ProviderChoice?
    let submit: (ProviderChoice) -> Void
    @State private var address = ""
    @State private var model = ""
    @State private var checkingClaude = false

    private var source: ProviderConnection? { settings.connection(item) }

    private var draft: ProviderChoice? {
        guard !checkingClaude else { return nil }
        let id = model.trimmingCharacters(in: .whitespacesAndNewlines)
        if id.isEmpty { return nil }
        if task == .cleanup, case .api(let provider) = item {
            let choice = ProviderChoice.cleanup(provider, id, address)
            return settings.isValid(choice) ? choice : nil
        }
        if task == .summaries, case .api(let provider) = item {
            let choice = ProviderChoice.summary(.api(provider, id, address: address))
            return settings.isValid(choice) ? choice : nil
        }
        return task == .polish && settings.canUseClaude(id) ? .polish(id) : nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Look.Space.x16) {
            Label {
                Text(task == .polish ? task.rawValue : task.rawValue + " model").font(Look.groupLabel)
            } icon: {
                ProviderMark(item: item)
            }
            if item == .claudeCLI {
                if !settings.offersClaudeSetup {
                    Text("Claude Code is unavailable on this channel.").settingsNote()
                } else if settings.accounts.claudeCodePath == nil {
                    ClaudeInstallField(settings: settings)
                } else {
                    Text(
                        "Claude Code checks your sign-in and models on this Mac. Nothing you said is sent. Usage depends on your Claude Code account."
                    ).settingsNote()
                }
            }
            if source?.usesPublicCatalog != true && item != .claudeCLI { TextField("Model ID", text: $model) }
            if let source, task == .polish || source.usesPublicCatalog {
                CatalogPicker(
                    settings: settings, source: source, operation: task == .polish ? .polish : .cleanup,
                    model: $model, checkingClaude: $checkingClaude)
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
            } else if task == .summaries, case .api(let provider) = item {
                address = settings.cleanup.address(for: provider)
                model =
                    settings.summaryModel.item == item
                    ? settings.summaryModel.id : settings.recommendedSummary(from: item)?.id ?? ""
            } else if task == .polish {
                model = settings.accounts.claudeModel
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
    var checkingClaude: Binding<Bool> = .constant(false)
    @State private var loading = false
    @State private var message: String?

    @State private var needsLogin = false
    @State private var signingIn = false

    private var signInProblem: String? { source == .claudeCLI ? settings.claudeSignInProblem : nil }

    private var rows: [ProviderModel] {
        settings.models(source, for: operation)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Look.Space.x8) {
            HStack {
                Button(source == .claudeCLI ? "Check again" : "Load models") { loading = true }
                    .morseButton().disabled(loading)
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
            if source == .claudeCLI, needsLogin || signInProblem != nil {
                if loading, signingIn {
                    Text("Finish signing in through Claude Code in your browser.").settingsNote()
                } else if !loading {
                    Button("Sign in with Claude") {
                        signingIn = true; loading = true
                    }.morseButton(primary: true)
                }
            }
            if source == .claudeCLI, signInProblem == nil, let method = settings.claudeSignInMethod {
                Text("Claude Code sign-in · \(method)").settingsNote()
            }
            if source.usesPublicCatalog, !model.isEmpty { Text(model).settingsNote() }
            if let problem = message ?? signInProblem {
                Text(problem).settingsNote()
            } else if settings.hasCatalog(source) && rows.isEmpty {
                Text("No compatible models available.").settingsNote()
            } else if !model.isEmpty, source.usesPublicCatalog || source == .claudeCLI,
                settings.hasCatalog(source),
                !rows.contains(where: { $0.id == model })
            {
                Text("Model unavailable. Choose another model.").settingsNote()
            }
        }
        .onAppear { if source == .claudeCLI && !AppDefaults.snapshotting { loading = true } }
        .task(id: loading) {
            guard loading, !AppDefaults.snapshotting else { return }
            if source == .claudeCLI { checkingClaude.wrappedValue = true }
            defer {
                checkingClaude.wrappedValue = false
                loading = false
                signingIn = false
            }
            message = nil
            do {
                if signingIn { try await settings.loginToClaude() }
                try await settings.load(source)
                needsLogin = false
                if source == .claudeCLI, model.isEmpty {
                    model =
                        rows.first(where: { $0.id.localizedCaseInsensitiveContains("sonnet") })?.id
                        ?? (rows.count == 1 ? rows[0].id : "")
                }
            } catch {
                guard !Task.isCancelled else { return }
                needsLogin = source == .claudeCLI && (settings.needsClaudeLogin(error) || signingIn)
                message = signingIn ? "Sign-in didn’t finish. Try again." : modelLoadFailure(error, from: source)
            }
        }
        .onChange(of: message ?? signInProblem) { _, value in
            if let value { AccessibilityNotification.Announcement(value).post() }
        }
    }
}

func modelLoadFailure(_ error: any Error, from source: ProviderConnection) -> String {
    if case AssistantError.notSetUp(let message) = error { return message }
    if case AssistantError.badKey = error { return "Key rejected. Replace the key in Settings." }
    if case AssistantError.server(403) = error, !source.usesPublicCatalog {
        return "This key can’t list its models. Morse can still use it."
    }
    return "Couldn’t load models. Try again."
}

private struct ClaudeInstallField: View {
    let settings: ProviderSettings
    @State private var installing = false
    @State private var failed = false

    var body: some View {
        Text(
            "Morse needs Claude Code to polish a past dictation. Install it from Anthropic for your Mac account, then sign in through your browser."
        ).settingsNote()
        if installing {
            ProgressView("Installing Claude Code…").controlSize(.small)
        } else {
            Button("Install Claude Code") { installing = true }.morseButton(primary: true)
            Button("Already installed? Check again") {
                guard settings.offersClaudeSetup else { return }
                settings.setClaudeCodeAvailable(true)
                failed = settings.accounts.claudeCodePath == nil
            }.settingsLink()
        }
        if failed {
            Text("Couldn’t find a working installation. Check Anthropic’s setup instructions and try again.")
                .settingsNote()
            Link("Claude Code setup", destination: URL(string: "https://code.claude.com/docs/en/setup")!)
        }
        Color.clear.frame(height: 0).task(id: installing) {
            guard installing, !AppDefaults.snapshotting else { return }
            failed = false
            defer { installing = false }
            do { try await settings.installClaude() } catch { failed = !Task.isCancelled }
        }
    }
}
