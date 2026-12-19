import MorseModels
import MorseSpeech
import SwiftUI

/// A way into the floating chat even when Dictation's idle pill is hidden.
struct AssistantPage: View {
    let model: AppModel
    let settings: () -> Void
    @State private var resuming: ModelSelection?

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
                            Text("“What’s the shortcut for a screenshot?”")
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
        .task(id: resuming) {
            guard let saved = resuming else { return }
            // On a cold launch the installed voice isn't in the library's cache yet.
            await model.library.refresh()
            guard !Task.isCancelled, resuming == saved else { return }
            resuming = nil
            guard model.assistant.pausedSelection == saved else { return }
            resume(saved)
        }
    }

    private var enabled: Binding<Bool> {
        Binding(get: { model.assistant.isOn }) { on in
            if !on {
                resuming = nil
                model.assistant.pause()
            } else if let saved = model.assistant.pausedSelection {
                resuming = saved
            } else {
                settings()
            }
        }
    }

    private func resume(_ saved: ModelSelection) {
        guard model.providers.canUse(saved) else { return settings() }
        // A voice download still needs the review used for a new model.
        if !model.ready(.voice(model.assistant.localVoice)) {
            settings()
            MainWindow.settings.push(.review(.assistant(saved)))
        } else if !model.providers.select(saved) {
            settings()
        }
    }

    private func modelButton(compact: Bool) -> some View {
        let choice = model.assistant.selection ?? model.assistant.pausedSelection
        let name = choice.map { model.providers.label(.assistant($0)) } ?? "Choose model"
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
                Button("Review Assistant Settings…", action: settings).morseButton(primary: true)
            } else if model.assistant.isOn {
                HStack(spacing: Look.Space.x12) {
                    Button("Open Chat") { model.openChat() }
                        .morseButton(primary: true)
                        .disabled(!model.canOpenChat)
                    if model.assistant.liveEnabled {
                        if model.doing.call != nil {
                            Button("End Live") { model.doing.endLive() }.morseButton(primary: false)
                        } else if model.providers.canUse(model.assistant.liveModel.provider) {
                            Button("Start Live") { model.doing.startLive() }
                                .morseButton(primary: false)
                                .disabled(!model.doing.canStartLive)
                        } else {
                            Button("Set Up Live…", action: settings).morseButton(primary: false)
                        }
                    }
                }
                if model.assistant.liveEnabled { Text(model.assistantKeyHint).settingsNote() }
            } else if model.assistant.pausedSelection == nil {
                Text("Choose a model that can read your screen to turn on Assistant.")
                    .settingsNote()
                Button("Set Up Assistant…", action: settings).morseButton(primary: true)
            }
        }
    }
}
