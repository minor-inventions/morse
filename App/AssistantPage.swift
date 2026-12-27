import MorseModels
import MorseSpeech
import SwiftUI

/// A way into the floating chat even when Dictation's idle pill is hidden.
struct AssistantPage: View {
    let model: AppModel
    let settings: () -> Void

    @State private var exporting = false

    var body: some View {
        GeometryReader { space in
            let inset = Look.inset(for: space.size.width)
            VStack(alignment: .leading, spacing: 0) {
                FeatureHeader(model: model, page: .assistant, enabled: enabled, inset: inset, empty: true) {
                    modelButton(compact: inset == Look.formMargin)
                }
                ScrollView {
                    VStack(alignment: .leading, spacing: Look.Space.x24) {
                        start
                        VStack(alignment: .leading, spacing: Look.Space.x8) {
                            Text("Try asking").font(Look.section).accessibilityAddTraits(.isHeader)
                            Text("“Open Calculator.”")
                            if model.assistant.selection == nil {
                                Text("“Search my files for receipts.”")
                            } else {
                                Text("“What’s the shortcut for a screenshot?”")
                            }
                        }
                        if !model.recent.isPrivate, model.recent.entries.contains(where: \.isAssistant) {
                            Button {
                                model.pruneHistory()
                                exporting = true
                            } label: {
                                Label("Export requests…", systemImage: "square.and.arrow.up")
                            }
                            .morseButton()
                            .help("Review and share recent assistant requests from this Mac")
                        }
                    }
                    .padding(.top, Look.Space.x8)
                    .padding(.bottom, Look.Space.x32)
                    .modifier(PageColumn(inset: inset))
                }
            }
            .foregroundStyle(Look.ink)
        }
        .toolbar { ToolbarSteady() }
        .sheet(isPresented: $exporting) { RequestExportSheet(model: model) }
    }

    private var enabled: Binding<Bool> {
        Binding(get: { model.assistant.isOn }) { on in
            if !on {
                model.assistant.pause()
            } else if model.assistant.macCommandsPaused {
                model.assistant.brain = .macCommands
            } else if let saved = model.assistant.pausedSelection {
                resume(saved)
            } else {
                settings()
            }
        }
    }

    private func resume(_ saved: ModelSelection) {
        guard model.providers.canUse(saved) else { return settings() }
        if !model.providers.select(saved) {
            settings()
        }
    }

    private func modelButton(compact: Bool) -> some View {
        let choice = model.assistant.selection ?? model.assistant.pausedSelection
        let name =
            choice.map { model.providers.label(.assistant($0)) }
            ?? (model.assistant.brain == .macCommands ? "Mac commands" : "Assistant settings")
        return Button(action: settings) {
            PaperTrigger(open: false) {
                HStack(spacing: Look.Space.x6) {
                    if !compact {
                        if let item = choice?.connection.item { ProviderMark(item: item, size: Look.Space.x16) }
                        Text(name).font(Look.bodyMedium).lineLimit(1).truncationMode(.middle)
                    }
                    Image(systemName: "gearshape")
                }
            }
        }
        .buttonStyle(.plain)
        .help("Assistant settings")
        .accessibilityLabel("Assistant settings")
        .accessibilityValue(name)
    }

    private var start: some View {
        VStack(alignment: .leading, spacing: Look.Space.x12) {
            Text("Ask Morse to do something on your Mac or show you how.").font(Look.reading)
            if let problem = model.providers.problem(for: .assistant) {
                Text(problem).settingsNote()
                Button("Review Assistant Settings…", action: settings).morseButton(primary: !model.assistant.isOn)
            }
            if model.assistant.isOn {
                HStack(spacing: Look.Space.x12) {
                    Button("Open Chat") { model.openChat() }
                        .morseButton(primary: true)
                        .disabled(!model.canOpenChat)
                    Button(model.recent.isPrivate ? "End Private Chat" : "Private Chat") {
                        model.togglePrivateChat()
                        if model.recent.isPrivate { model.openChat() }
                    }
                    .morseButton()
                    .disabled(!model.canOpenChat || model.doing.session.phase.isRunning)
                    .help("Nothing said in a private chat is saved or remembered")
                }
            } else if model.assistant.pausedSelection == nil, model.providers.problem(for: .assistant) == nil {
                Text("Choose Mac commands to get started without an account.").settingsNote()
                Button("Set Up Assistant…", action: settings).morseButton(primary: true)
            }
        }
    }
}
